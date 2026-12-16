# Test the pinned Fastlane adapter without signing in or requesting a certificate.
require "fastlane"
require_relative "installer_g2"

InstallerG2.enable
runner = Cert::Runner.new
Cert.config = { type: "developer_id_installer" }
abort "Expected Developer ID Installer G2" unless runner.certificate_type == InstallerG2::CURRENT
Cert.config = { type: "developer_id_application" }
abort "Application certificate selection changed" unless runner.certificate_type == "DEVELOPER_ID_APPLICATION_G2"

class FixtureCertificates
  Certificate = Struct.new(:certificate_type)

  def get_certificates(filter:, **)
    raise "Unexpected portal filter" unless filter == { displayName: "fixture" }
    self
  end

  def all_pages
    [self]
  end

  def to_models
    [InstallerG2::CURRENT, InstallerG2::ORIGINAL, "DEVELOPER_ID_APPLICATION_G2"].map { |type| Certificate.new(type) }
  end
end

found = Spaceship::ConnectAPI::Certificate.all(
  client: FixtureCertificates.new,
  filter: { certificateType: InstallerG2::ORIGINAL, displayName: "fixture" }
)
abort "Unexpected installer types" unless found.map(&:certificate_type) == [InstallerG2::CURRENT, InstallerG2::ORIGINAL]
puts "Verified G2 issuance selection, installer discovery and independent app signing."
