# Fastlane 2.243 only requests the original Developer ID Installer certificate.
# Remove this bootstrap-only adapter when fastlane/fastlane#29677 ships.
require "cert"
require "cert/runner"
require "spaceship"

module InstallerG2
  ORIGINAL = "DEVELOPER_ID_INSTALLER"
  CURRENT = "DEVELOPER_ID_INSTALLER_G2"

  module Issuance
    def certificate_types
      types = super
      types == [ORIGINAL] ? [CURRENT, ORIGINAL] : types
    end
  end

  module Discovery
    def all(filter: {}, **options)
      types = Array(filter[:certificateType]).flat_map { |type| type.split(",") }
      return super if (types & [ORIGINAL, CURRENT]).empty?

      # The portal does not accept installer types as server-side filters.
      types << CURRENT if types.include?(ORIGINAL)
      super(filter: filter.except(:certificateType), **options).select do |certificate|
        types.include?(certificate.certificate_type)
      end
    end
  end

  def self.enable
    return if Spaceship::ConnectAPI::Certificate::CertificateType.const_defined?(:DEVELOPER_ID_INSTALLER_G2)
    raise "Review installer support after upgrading Fastlane" unless Fastlane::VERSION == "2.243.0"

    Cert::Runner.prepend(Issuance)
    Spaceship::ConnectAPI::Certificate.singleton_class.prepend(Discovery)
  end
end
