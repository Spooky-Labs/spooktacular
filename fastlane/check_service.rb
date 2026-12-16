# Exercise the installed control script against a temporary tree. Never invoke
# sudo, launchctl or change a real user's storage when testing the package.
require "tmpdir"
require "fileutils"
require "open3"

abort "Run service checks as a non-root user" if Process.uid.zero?
Dir.mktmpdir("spook-service") do |root|
  source = File.read(File.expand_path("../Service/service-control", __dir__))
  fixture = source.sub('[[ $EUID == 0 ]]', '[[ $EUID != 0 ]]')
                  .gsub("/Library/", "#{root}/Library/")
                  .sub("/private/var/run/", "#{root}/")
                  .sub("/Applications/", "#{root}/Applications/")
  stubs = <<~'BASH'
    id() {
        case "$*" in
            "-un 501") echo operator ;;
            "-u 501"|"-u operator") echo 501 ;;
            "-u root") echo 0 ;;
            *) return 1 ;;
        esac
    }
    stat() {
        case "$3" in
            *Operator) echo 0:700 ;;
            *) echo 501:700 ;;
        esac
    }
    chown() { :; }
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
    env = { "TEST_ROOT" => root, "TEST_REPORT" => report, "SUDO_UID" => "501" }
    out, err, status = Open3.capture3(env, "/bin/bash", script, *args)
    raise "Unexpected #{args} result for #{report}: #{out} #{err}" unless status.success? == success
    raise "Stale gate" if File.exist?("#{root}/com.spooktacular.app.maintenance")
  end
  call.call(["restore"])
  raise "Unattended install selected an operator" if File.exist?(job)
  call.call(["configure", "root"], "ready", false)
  FileUtils.mkdir_p(storage)
  call.call(["configure"], "ready", false)
  Dir.rmdir(storage)
  call.call(["configure"])
  original = File.read(job)
  raise "Wrong operator" unless original.include?("<string>501</string>")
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
  puts "Service fixture passed: first install, operator, busy/error refusal, removal, restore and disk retention"
end
