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
            "-un 501"|"-un operator") echo operator ;;
            "-u 501"|"-u operator") echo 501 ;;
            "-un _vmservice"|"-un 502") echo _vmservice ;;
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
        local marker="$TEST_ROOT/loaded"
        if [[ "$*" == *com.spooktacular.app.connect* ]]; then marker="$TEST_ROOT/connection"; fi
        case "$1" in
            print)
                [[ $TEST_REPORT != unknown ]] || return 1
                [[ -e "$marker" ]] || return 113 ;;
            bootstrap) touch "$marker" ;;
            bootout) rm "$marker" ;;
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
  call = lambda do |args, report = "ready", success = true, caller = "501"|
    env = { "TEST_ROOT" => root, "TEST_REPORT" => report, "SUDO_UID" => caller,
            "TEST_ACCOUNT" => account, "TEST_UID" => uid }
    out, err, status = Open3.capture3(env, "/bin/bash", script, *args)
    raise "Unexpected #{args} result for #{report}: #{out} #{err}" unless status.success? == success
    raise "Stale gate" if File.exist?("#{root}/com.spooktacular.app.maintenance")
    err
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
  record = "#{storage} Operator/#{File.basename(job)}"
  other = account == "operator" ? "_vmservice" : "operator"
  call.call(["configure", "operator", account])
  call.call(["configure", "501", uid])
  call.call(["configure", "operator"])
  call.call(["configure", "operator", ""], "ready", false)
  call.call(["configure", "operator", account, "extra"], "ready", false)
  call.call(["configure", "unknown"], "ready", false)
  conflict = lambda do |*args|
    err = call.call(["configure", *args], "ready", false)
    raise "Missing saved account guidance" unless err.include?("operator UID 501 and service account #{account}")
    raise "Modified operator record" unless File.read(record) == original
    raise "Modified storage" unless File.read("#{storage}/disk") == "preserved"
  end
  conflict.call("operator", other)
  conflict.call("_vmservice", account)
  raise "Changed active job" unless File.read(job) == original && File.exist?("#{root}/loaded")
  link = File.join(File.dirname(job), "com.spooktacular.app.connect.plist")
  origin = "https://control.example.org:7443"
  call.call(["connect-install", origin], "ready", false, "502")
  %w[https://host/</string> https://host:0 https://host:65536 http://host].each do |bad|
    call.call(["connect-install", bad], "ready", false)
  end
  raise "Refused opt-in changed startup" if File.exist?(link)
  call.call(["connect-install", origin])
  call.call(["connect-install", origin])
  call.call(["connect-install", "https://other.example.org"], "ready", false)
  link_config = JSON.parse(IO.popen(["plutil", "-convert", "json", "-o", "-", link], &:read))
  raise "Connection could run as wrong user" unless link_config.fetch("UserName") == "operator"
  raise "Unexpected connection program" unless link_config.fetch("ProgramArguments") ==
    ["#{root}/Applications/Spooktacular.app/Contents/Helpers/spook", "connect", origin]
  call.call(["connect-uninstall"], "ready", false, "502")
  raise "Not persistent" unless link_config.fetch("KeepAlive")
  %w[busy unknown unavailable].each do |report|
    error = call.call(["detach"], report, false)
    raise "Missing busy-host guidance" if report == "busy" && !error.include?("spook doctor --upgrade")
    raise "Detached active service" unless File.exist?("#{root}/loaded") && File.read(job) == original
  end
  raise "Busy upgrade detached connection" unless File.exist?(link) && File.exist?("#{root}/connection")
  call.call(["detach"])
  raise "Connection left running" if File.exist?(link) || File.exist?("#{root}/connection")
  conflict.call("operator", other)
  raise "Service still present" if File.exist?(job) || File.exist?("#{root}/loaded")
  call.call(["restore"])
  call.call(["configure"])
  raise "Upgrade lost opt-in" unless File.exist?(link) && File.exist?("#{root}/connection")
  call.call(["connect-uninstall"])
  call.call(["connect-uninstall"])
  call.call(["restore"])
  raise "Uninstall left connection" if File.exist?(link) || File.exist?("#{root}/connection")
  raise "Operator changed" unless File.read(job) == original
  raise "Data loss" unless File.read("#{storage}/disk") == "preserved"
  # Simulate the operator record retained by an earlier package after detach.
  call.call(["detach"])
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
    pkgutil() {
      [[ "$*" == "--pkg-info-plist com.spooktacular.app.pkg" && -f "$TEST_ROOT/receipt" ]] || return 1
      cat "$TEST_ROOT/receipt"
    }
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
  detached = "#{root}/detached"
  File.write("#{root}/service-control", %Q{[[ $1 == detach ]] && touch "#{detached}"\n})
  helper = "#{root}/Library/PrivilegedHelperTools/com.spooktacular.app.service"
  cli = "#{root}/usr/local/bin/spook"
  app = "#{root}/Applications/Spooktacular.app"
  manual = "#{root}/usr/local/share/man/man1/spook.1"
  pending = "#{root}/private/var/db/com.spooktacular.app.installing"
  [helper, cli, manual, pending, app].each { |p| FileUtils.mkdir_p(File.dirname(p)) }
  env = { "SIGNATURE" => "valid", "LEGACY_DIGEST" => "unrecognized", "TEST_ROOT" => root }
  check = lambda do |script, success|
    _, err, status = Open3.capture3(env, "/bin/bash", "#{root}/#{script}", "pkg", "/", "/")
    raise "Unexpected #{script} recovery result: #{err}" unless status.success? == success
    err
  end
  app_info = "#{app}/Contents/Info.plist"
  plist = lambda do |version, build|
    JSON.generate("CFBundleShortVersionString" => version, "CFBundleVersion" => build)
  end
  File.write("#{root}/incoming.plist", plist.call("0.8.1", "158"))
  FileUtils.mkdir_p("#{app}/Contents")
  [
    # Receipt, bundle, build, expected maintenance permission
    ["0.7.0", "0.7.0", "153", true],
    ["0.8.1", "0.8.1", "158", true],
    ["0.7.0", "0.8.0", "157", true],
    ["0.10.0", "0.8.0", "157", false],
    ["0.7.0", "0.9.0", "157", false],
    ["0.8.1", "0.8.1", "159", false],
    ["0.8.0", "0.8.0", "1000", false],
    ["broken", "0.8.0", "157", false],
    ["0.8.0", "broken", "157", false],
    ["0.8.0", "0.8.0", "bad", false]
  ].each do |receipt, version, build, allowed|
    File.write("#{root}/receipt", JSON.generate("pkg-version" => receipt))
    File.write(app_info, plist.call(version, build))
    err = check.call("preinstall", allowed)
    raise "Wrong detach state for #{[receipt, version, build]}" unless File.exist?(detached) == allowed
    raise "Missing version diagnostic" unless allowed || err.match?(/Refusing downgrade|Invalid (pkg-version|CFBundle)/)
    FileUtils.rm_f(detached)
  end
  File.delete("#{root}/receipt")
  File.write(app_info, plist.call("0.10.0", "157"))
  raise "Receiptless downgrade" unless check.call("preinstall", false).include?("Refusing downgrade")
  FileUtils.remove_entry(app)
  File.write("#{root}/receipt", JSON.generate("pkg-version" => "1.0.0"))
  raise "Missing app bypassed receipt" unless check.call("preinstall", false).include?("Refusing downgrade")
  File.delete("#{root}/receipt")
  check.call("preinstall", true)
  raise "Expected clean setup without maintenance" unless File.directory?(pending) && !File.exist?(detached)
  Dir.rmdir(pending)
  puts "Package version preflight passed"
  File.write(cli, "manual install")
  check.call("preinstall", false)
  FileUtils.mkdir_p("#{app}/Contents")
  File.write(app_info, plist.call("0.2.0", "1"))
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
