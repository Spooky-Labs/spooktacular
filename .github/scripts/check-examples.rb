# Run both first-boot scripts offline. Only the simulated guest has a home here.
require "digest"
require "fileutils"
require "open3"
require "tmpdir"

def executable(path, body)
  File.write(path, "#!/bin/bash\nset -eu\n#{body}\n")
  File.chmod(0o755, path)
end

%w[github gitlab].each do |provider|
  path = File.expand_path("../../examples/#{provider}-runner.sh", __dir__)
  source = File.read(path)
  system("/bin/bash", "-n", path, exception: true)
  abort "Missing checksum in #{path}" unless source.match?(/^sha256='[a-f0-9]{64}'$/)
  # Never invoke privileged host commands. The stub also checks the selected user.
  script = source.sub("/usr/bin/id", "guest_id").sub("/usr/bin/sudo", "guest_sudo")
  abort "Unsafe fixture" if script.include?("/usr/bin/sudo") || !script.include?("exec guest_sudo ")
  Dir.mktmpdir do |root|
    bin = File.join(root, "bin")
    Dir.mkdir(bin)
    executable("#{bin}/guest_id", '[[ $1 == -u && $2 == builder ]] && echo 501 || echo 0')
    executable("#{bin}/guest_sudo", <<~'SH')
      [[ "$*" == "-n -H -u builder -- /bin/bash -se" ]] || exit 90
      exec /bin/bash -se
    SH
    executable("#{bin}/uname", 'if [[ $1 == -s ]]; then echo Darwin; else echo arm64; fi')
    executable("#{bin}/sleep", 'echo "$1" >> "$HOME/delays"')
    executable("#{bin}/curl", <<~'SH')
      echo request >> "$HOME/requests"
      case "$SCENARIO" in
        tls) exit 60 ;;
        dns) exit 6 ;;
        retry) [[ -e "$HOME/delays" ]] || exit 6 ;;
        corrupt) echo broken > package; exit 0 ;;
      esac
      cp "$FIXTURE" package
    SH
    payload = File.join(root, "payload")
    if provider == "github"
      Dir.mkdir("#{root}/bin-tools")
      Dir.mkdir("#{root}/bin-tools/bin")
      executable("#{root}/bin-tools/run.sh", "exit 1")
      executable("#{root}/bin-tools/bin/Runner.Listener", '[[ $1 == --version ]] && echo installed')
      system("tar", "-czf", payload, "-C", "#{root}/bin-tools", "run.sh", "bin", exception: true)
    else
      executable(payload, '[[ $1 == --version ]] && echo installed')
    end
    script = script.sub(/^sha256='[a-f0-9]{64}'$/, "sha256='#{Digest::SHA256.file(payload).hexdigest}'")
    { "retry" => [0, 2], "root" => [64, 0], "corrupt" => [1, 1], "dns" => [6, 4], "tls" => [60, 1] }.each do |scenario, (code, attempts)|
      home = File.join(root, scenario)
      Dir.mkdir(home)
      env = { "HOME" => home, "TMPDIR" => home, "PATH" => "#{bin}:/usr/bin:/bin",
              "FIXTURE" => payload, "SCENARIO" => scenario,
              "SPOOK_GUEST_USER" => scenario == "root" ? "root" : "builder" }
      out, err, status = Open3.capture3(env, "/bin/bash", "-c", script, unsetenv_others: true, chdir: home)
      calls = File.exist?("#{home}/requests") ? File.readlines("#{home}/requests").length : 0
      unless status.exitstatus == code && calls == attempts && out.include?("installed") == code.zero?
        abort "#{provider} #{scenario}: exit #{status.exitstatus}, #{calls} downloads. #{out} #{err}"
      end
      abort "Failed download left an installation" if code != 0 && File.exist?("#{home}/#{provider == 'github' ? 'actions-runner' : 'bin'}")
    end
  end
end
puts "Runner scripts passed account, retry, checksum and version checks."
