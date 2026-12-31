#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint nl_wcdb.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'nl_wcdb_dart'
  s.version          = '0.6.1'
  s.summary          = 'Flutter plugin wrapping Tencent WCDB (iOS + Android).'
  s.description      = <<-DESC
SQL-level API, encryption, transactions, Dart-side WINQ subset and ORM,
plus native repair and backup on iOS, over Tencent WCDB.
                       DESC
  s.homepage         = 'https://github.com/NealWills/nl_wcdb_dart'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'NealWills' => 'https://github.com/NealWills' }
  s.source           = { :path => '.' }
  s.source_files = 'nl_wcdb_dart/Sources/nl_wcdb_dart/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '15.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'

  # If your plugin requires a privacy manifest, for example if it uses any
  # required reason APIs, update the PrivacyInfo.xcprivacy file to describe your
  # plugin's privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  # s.resource_bundles = {'nl_wcdb_dart_privacy' => ['nl_wcdb_dart/Sources/nl_wcdb_dart/PrivacyInfo.xcprivacy']}
end
