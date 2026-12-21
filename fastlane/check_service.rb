# Exercise the installed control script against a temporary tree. Never invoke
# sudo, launchctl or change a real user's storage when testing the package.
require "tmpdir"
require "json"
require "fileutils"
require "open3"

abort "Run service checks as a non-root user" if Process.uid.zero?
check_service = lambda do |root, account, uid|
  source = File.read(File.expand_path("../Installer/Scripts/service-control", __dir__))
  fixture = source.sub('[[ $EUID == 0 ]]', '[[ $EUID != 0 ]]')
                  .gsub("/Library/", "#{root}/Library/")
                  .sub("/private/var/run/", "#{root}/")
                  .sub("/Applications/", "#{root}/Applications/")
  stubs = <<~'BASH'
    id() {
        case "$*" in
            "-un 501") echo operator ;;
            "-u 501"|"-u operator") echo 501 ;;
            "-un _vmservice") echo _vmservice ;;
            "-u _vmservice") echo 502 ;;
            "-un root") echo root ;;
            "-u root") echo 0 ;;
            *) return 1 ;;
        esac
    }
    stat() {
        case "$3" in
            *Operator) echo 0:700 ;;
            *) echo "$TEST_UID:700" ;;
        esac
    }
    chown() { [[ "$1" == "$TEST_ACCOUNT" && "$2" == "$storage" ]]; }
    install() { cp "$7" "$8"; }
    launchctl() {
        case "$1" in
            print)
                [[ $TEST_REPORT != unknown ]] || return 1
                [[ -e "$TEST_ROOT/loaded" ]] || return 113 ;;
            bootstrap) touch "$TEST_ROOT/loaded" ;;
            bootout) rm "$TEST_ROOT/loaded" ;;
            *) exit 1 ;;
        esac
    }
    sudo() {
        [[ "$2" == "#501" && -d "$gate" ]] || return 1
        [[ $TEST_REPORT != unavailable ]] || return 1
        echo "Maintenance      $TEST_REPORT"
    }
  BASH
  script = "#{root}/fixture"
  File.write(script, fixture.sub("umask 022") { "umask 022\n#{stubs}" })
  job = "#{root}/Library/LaunchDaemons/com.spooktacular.app.daemon.plist"
  storage = "#{root}/Library/Application Support/Spooktacular"
  [File.dirname(job), File.dirname(storage)].each { |dir| FileUtils.mkdir_p(dir) }
  call = lambda do |args, report = "ready", success = true|
    env = { "TEST_ROOT" => root, "TEST_REPORT" => report, "SUDO_UID" => "501",
            "TEST_ACCOUNT" => account, "TEST_UID" => uid }
    out, err, status = Open3.capture3(env, "/bin/bash", script, *args)
    raise "Unexpected #{args} result for #{report}: #{out} #{err}" unless status.success? == success
    raise "Stale gate" if File.exist?("#{root}/com.spooktacular.app.maintenance")
  end
  call.call(["restore"])
  raise "Unattended install selected an operator" if File.exist?(job)
  call.call(["configure", "root"], "ready", false)
  call.call(["configure", "operator", "root"], "ready", false)
  FileUtils.mkdir_p(storage)
  call.call(["configure"], "ready", false)
  Dir.rmdir(storage)
  call.call(account == "operator" ? ["configure"] : ["configure", "operator", account])
  original = File.read(job)
  raise "Wrong operator" unless original.include?("<string>501</string>")
  raise "Wrong service user" unless original.include?("<key>UserName</key><string>#{account}</string>")
  association = "AssociatedBundleIdentifiers"
  check_association = lambda do
    value, status = Open3.capture2("plutil", "-extract", association, "json", "-o", "-", job)
    raise "Missing app association" unless status.success? && JSON.parse(value) == ["com.spooktacular.app"]
  end
  check_association.call
  File.write("#{storage}/disk", "preserved")
  %w[busy unknown unavailable].each do |report|
    call.call(["detach"], report, false)
    raise "Detached active service" unless File.exist?("#{root}/loaded") && File.read(job) == original
  end
  call.call(["detach"])
  raise "Service still present" if File.exist?(job) || File.exist?("#{root}/loaded")
  call.call(["restore"])
  call.call(["configure"])
  raise "Operator changed" unless File.read(job) == original
  raise "Data loss" unless File.read("#{storage}/disk") == "preserved"
  # Simulate the operator record retained by an earlier package after detach.
  call.call(["detach"])
  record = "#{storage} Operator/#{File.basename(job)}"
  system("plutil", "-remove", association, record, exception: true)
  call.call(["restore"])
  check_association.call
  raise "Changed operator on upgrade" unless File.read(job).include?("<string>501</string>") &&
                                             File.read(job).include?("<string>#{account}</string>")
  raise "Record and service diverged" unless FileUtils.compare_file(record, job)
  call.call(["detach"])
  call.call(["restore"])
  check_association.call
  puts "Verified service install, maintenance, restore and disk retention for #{account}"
end
{ "operator" => "501", "_vmservice" => "502" }.each do |account, uid|
  Dir.mktmpdir("spook-service") { |root| check_service.call(root, account, uid) }
end

# Simulate a receipt-less package on a throwaway volume. All paths, signature
# probes and the service hook are redirected before running either script.
Dir.mktmpdir("spook-recovery") do |root|
  stubs = <<~'BASH'
    pkgutil() { return 1; }
    stat() { echo 0; }
    codesign() { [[ "$SIGNATURE" == valid ]]; }
    uname() { echo arm64; }
    sw_vers() { echo 27.0; }
    shasum() {
      case "${!#}" in
        */spook.1) echo f8ade86896fefd6f143570c917103825995700fa340538d9249e51c01b0493ff ;;
        *) echo "$LEGACY_DIGEST" ;;
      esac
    }
  BASH
  %w[preinstall postinstall].each do |name|
    source = File.read(File.expand_path("../Installer/Scripts/#{name}", __dir__))
    fixture = source.gsub(%r{/(?:Applications|Library|usr/local|private/var/db)/}) { |path| root + path }
    File.write("#{root}/#{name}", fixture.sub("set -euo pipefail") { "set -euo pipefail\n#{stubs}" })
  end
  File.write("#{root}/service-control", "exit 0\n")
  helper = "#{root}/Library/PrivilegedHelperTools/com.spooktacular.app.service"
  cli = "#{root}/usr/local/bin/spook"
  app = "#{root}/Applications/Spooktacular.app"
  manual = "#{root}/usr/local/share/man/man1/spook.1"
  pending = "#{root}/private/var/db/com.spooktacular.app.installing"
  [helper, cli, manual, pending, app].each { |p| FileUtils.mkdir_p(File.dirname(p)) }
  env = { "SIGNATURE" => "valid", "LEGACY_DIGEST" => "unrecognized" }
  check = lambda do |script, success|
    _, err, status = Open3.capture3(env, "/bin/bash", "#{root}/#{script}", "pkg", "/", "/")
    raise "Unexpected #{script} recovery result: #{err}" unless status.success? == success
  end
  File.write(cli, "manual install")
  check.call("preinstall", false)
  FileUtils.mkdir_p(app)
  File.write(helper, "legacy fixture")
  File.write(manual, "manual")
  check.call("preinstall", false)
  env["LEGACY_DIGEST"] = "8c258f1deb6d5866bc351958c51b455bddcaf8f2ced6d7cf5794cd9f5e80b18e"
  env["SIGNATURE"] = "invalid"
  check.call("preinstall", false)
  env["SIGNATURE"] = "valid"
  check.call("preinstall", true)
  raise "Legacy migration failed" if File.exist?(helper) || !File.directory?(pending)
  check.call("preinstall", true)
  restored = "#{root}/restored"
  File.write("#{root}/service-control", "touch '#{restored}'\n")
  FileUtils.mkdir_p(["#{app}/Contents/Helpers", "#{app}/Contents/Resources"])
  copy = "#{app}/Contents/Helpers/spook"
  resource = "#{app}/Contents/Resources/service-control"
  FileUtils.cp(cli, copy)
  FileUtils.cp("#{root}/service-control", resource)
  env["SIGNATURE"] = "invalid"
  check.call("postinstall", false)
  env["SIGNATURE"] = "valid"
  File.write(copy, "other binary")
  check.call("postinstall", false)
  FileUtils.cp(cli, copy)
  File.write(resource, "other resource")
  check.call("postinstall", false)
  raise "Restored an unverified payload" if File.exist?(restored) || !File.directory?(pending)
  FileUtils.cp("#{root}/service-control", resource)
  check.call("postinstall", true)
  raise "Skipped verified restore" unless File.exist?(restored)
  raise "Recovery marker survived" if File.exist?(pending)
  check.call("preinstall", false)
  puts "Package recovery fixture passed"
end
