require "open3"
require "tmpdir"
require "fileutils"

# Build an unsigned test product or a signed release from the same payload.
# The app is already sealed. Installer hooks run from the package's Scripts directory.
module SpookInstaller
  TEAM = "4AM5US9G8B"
  RECEIPT = "com.spooktacular.app.pkg"
  APP = "Applications/Spooktacular.app"
  CONTROL = "#{APP}/Contents/Resources/service-control"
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
    # pkgbuild assigns root ownership. The unprivileged daemon still needs its embedded profile.
    profile = "#{payload}/#{APP}/Contents/embedded.provisionprofile"
    if File.exist?(profile)
      raise "Unexpected profile link" if File.symlink?(profile)
      FileUtils.chmod(0o644, profile)
    end
    { CLIENT => "#{app}/Contents/Helpers/spook",
      MANUAL => "#{root}/Installer/Resources/spook.1" }.each do |dest, src|
      FileUtils.mkdir_p(File.dirname("#{payload}/#{dest}"))
      FileUtils.install(src, "#{payload}/#{dest}", mode: dest == MANUAL ? 0o644 : 0o755)
    end
    FileUtils.mkdir_p("#{work}/resources")
    %w[Welcome.txt Conclusion.txt].each do |file|
      FileUtils.cp("#{root}/Installer/Resources/#{file}", "#{work}/resources")
    end
    # Upgrades use this package's maintenance code, even on a host with an older installation.
    FileUtils.cp_r("#{root}/Installer/Scripts", "#{work}/scripts")
    # The preinstall script must know the incoming app version before payload extraction.
    FileUtils.cp("#{payload}/#{APP}/Contents/Info.plist", "#{work}/scripts/incoming.plist")
    run.call("cmp", "#{payload}/#{CONTROL}", "#{work}/scripts/service-control")
    FileUtils.cp("#{root}/LICENSE", "#{work}/resources/License.txt")
    dist = File.read("#{root}/Installer/Distribution.xml").gsub("VERSION_NUMBER", version)
    File.write("#{work}/Distribution.xml", dist)
    run.call("pkgbuild", "--root", payload, "--identifier", RECEIPT, "--version", version,
             "--install-location", "/", "--ownership", "recommended",
             "--scripts", "#{work}/scripts", "#{work}/#{COMPONENT}")
    signing = signed ? ["--sign", identity(keychain), "--timestamp"] : []
    signing.concat(["--keychain", keychain]) if signed && keychain
    run.call("productbuild", "--distribution", "#{work}/Distribution.xml", "--resources", "#{work}/resources",
             "--package-path", work, *signing, path)
    path
  end

  def self.inspect_package(root:, path:, version:, signed:, notarized: signed, verify_app: nil, &run)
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
      run.call("cmp", "#{work}/expanded/Resources/License.txt", "#{root}/LICENSE")
      component = "#{work}/expanded/#{COMPONENT}"
      info = File.read("#{component}/PackageInfo")
      raise "Unexpected receipt" unless info.include?(%(identifier="#{RECEIPT}")) && info.include?(%(version="#{version}"))
      payload = "#{component}/Payload"
      incoming = "#{component}/Scripts/incoming.plist"
      run.call("cmp", incoming, "#{payload}/#{APP}/Contents/Info.plist")
      raise "App and receipt versions differ" unless run.call("plutil", "-extract", "CFBundleShortVersionString", "raw", incoming).strip == version
      profile = "#{payload}/#{APP}/Contents/embedded.provisionprofile"
      if File.exist?(profile) || signed
        raise "Expected a readable embedded profile" unless File.file?(profile) && !File.symlink?(profile) &&
                                                           (File.stat(profile).mode & 0o777) == 0o644
      end
      run.call("cmp", "#{payload}/#{CLIENT}", "#{payload}/#{APP}/Contents/Helpers/spook")
      run.call("cmp", "#{payload}/#{MANUAL}", "#{root}/Installer/Resources/spook.1")
      run.call("cmp", "#{payload}/#{APP}/Contents/Resources/ThirdPartyNotices.txt", "#{root}/Installer/Resources/ThirdPartyNotices.txt")
      control = "#{payload}/#{CONTROL}"
      raise "Expected a non-executable service resource" unless File.file?(control) && !File.symlink?(control) && !File.executable?(control)
      raise "Unexpected standalone script" if File.exist?("#{payload}/Library/PrivilegedHelperTools/com.spooktacular.app.service")
      run.call("cmp", control, "#{root}/Installer/Scripts/service-control")
      run.call("cmp", control, "#{component}/Scripts/service-control")
      %w[preinstall postinstall].each do |script|
        run.call("cmp", "#{component}/Scripts/#{script}", "#{root}/Installer/Scripts/#{script}")
      end
      if signed
        raise "Missing app verifier" unless verify_app
        verify_app.call("#{payload}/#{APP}")
      end
    end
  end
end
