require "open3"
require "tmpdir"
require "fileutils"

# Build an unsigned test product or a signed release from the same payload.
# The app is already sealed. Installer resources and scripts stay outside it.
module SpookInstaller
  TEAM = "4AM5US9G8B"
  RECEIPT = "com.spooktacular.app.pkg"
  HELPER = "Library/PrivilegedHelperTools/com.spooktacular.app.service"
  APP = "Applications/Spooktacular.app"
  MANUAL = "usr/local/share/man/man1/spook.1"
  CLIENT = "usr/local/bin/spook"
  COMPONENT = "SpooktacularComponent.pkg"

  def self.identity(keychain = nil)
    output, status = Open3.capture2("security", "find-identity", "-v", *Array(keychain))
    raise "Cannot query signing identities" unless status.success?

    hash = output[/([0-9A-F]{40}) "Developer ID Installer: [^"]+ \(#{TEAM}\)"/i, 1]
    raise "Missing Developer ID Installer. Check the Match import and keychain." unless hash
    hash
  end

  def self.build(root:, work:, app:, version:, signed:, keychain: nil, &run)
    raise "Invalid package version" unless version.match?(/\A\d+\.\d+\.\d+\z/)

    payload = "#{work}/payload"
    path = "#{work}/Spooktacular-#{version}-macos-arm64.pkg"
    FileUtils.mkdir_p("#{payload}/Applications")
    run.call("ditto", app, "#{payload}/#{APP}")
    { CLIENT => "#{app}/Contents/Helpers/spook", HELPER => "#{root}/Service/service-control",
      MANUAL => "#{root}/docs/spook.1" }.each do |dest, src|
      FileUtils.mkdir_p(File.dirname("#{payload}/#{dest}"))
      FileUtils.install(src, "#{payload}/#{dest}", mode: dest == MANUAL ? 0o644 : 0o755)
    end
    FileUtils.cp_r("#{root}/Service/resources", "#{work}/resources")
    FileUtils.cp("#{root}/LICENSE", "#{work}/resources/License.txt")
    dist = File.read("#{root}/Service/Distribution.xml").gsub("VERSION_NUMBER", version)
    File.write("#{work}/Distribution.xml", dist)
    run.call("pkgbuild", "--root", payload, "--identifier", RECEIPT, "--version", version,
             "--install-location", "/", "--ownership", "recommended",
             "--scripts", "#{root}/Service/package", "#{work}/#{COMPONENT}")
    signing = signed ? ["--sign", identity(keychain), "--timestamp"] : []
    signing.concat(["--keychain", keychain]) if signed && keychain
    run.call("productbuild", "--distribution", "#{work}/Distribution.xml", "--resources", "#{work}/resources",
             "--package-path", work, *signing, path)
    path
  end

  def self.inspect_package(root:, path:, version:, signed:, notarized: signed, &run)
    if signed
      details = run.call("pkgutil", "--check-signature", path)
      raise "Unexpected installer signer" unless details.match?(/1\. Developer ID Installer: .+ \(#{TEAM}\)/)
      if notarized
        run.call("xcrun", "stapler", "validate", path)
        run.call("spctl", "--assess", "--type", "install", "--verbose", path)
      end
    end
    Dir.mktmpdir("spook-inspect") do |work|
      run.call("pkgutil", "--expand-full", path, "#{work}/expanded")
      component = "#{work}/expanded/#{COMPONENT}"
      info = File.read("#{component}/PackageInfo")
      raise "Unexpected receipt" unless info.include?(%(identifier="#{RECEIPT}")) && info.include?(%(version="#{version}"))
      payload = "#{component}/Payload"
      run.call("cmp", "#{payload}/#{CLIENT}", "#{payload}/#{APP}/Contents/Helpers/spook")
      run.call("cmp", "#{payload}/#{MANUAL}", "#{root}/docs/spook.1")
      run.call("cmp", "#{payload}/#{HELPER}", "#{root}/Service/service-control")
      %w[preinstall postinstall].each do |script|
        run.call("cmp", "#{component}/Scripts/#{script}", "#{root}/Service/package/#{script}")
      end
      if signed
        run.call("codesign", "--verify", "--strict", "--deep",
                 %Q(-R=anchor apple generic and certificate leaf[subject.OU] = "#{TEAM}" and identifier "com.spooktacular.app"),
                 "#{payload}/#{APP}")
      end
    end
  end
end
