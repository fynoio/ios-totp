Pod::Spec.new do |s|
  s.name             = 'FynoTOTP'
  s.version          = '1.1.0'
  s.summary          = 'Fyno TOTP SDK for iOS – Simple, secure, multi-tenant TOTP generation.'
  s.description      = <<-DESC
    FynoTOTP is a lightweight, secure TOTP generation SDK built for iOS.
    Supports multiple tenants, stores secrets in the Keychain, and generates
    RFC 6238 codes with SHA1, SHA256 or SHA512.
  DESC

  s.homepage         = 'https://github.com/fynoio/ios-totp'
  s.license          = { :type => 'MIT', :file => 'LICENSE' }
  s.author           = { 'Fyno' => 'tech@fyno.io' }
  s.social_media_url = 'https://twitter.com/fyno_io'

  # Replace with your actual source repo
  s.source           = { 
    :git => 'https://github.com/fynoio/ios-totp.git',
    :tag => s.version 
  }

  # Platform
  s.platform     = :ios, '15.0'
  s.swift_version = '5.0'

  # Source Files
  s.source_files = 'Sources/FynoTOTP/**/*.{swift}'
  s.resource_bundles = { 'FynoTOTP_Privacy' => ['Sources/FynoTOTP/PrivacyInfo.xcprivacy'] }

  s.dependency "FMDB", "~> 2.7.5"

  # Frameworks
  s.frameworks = 'Foundation', 'Security', 'CryptoKit'
end
