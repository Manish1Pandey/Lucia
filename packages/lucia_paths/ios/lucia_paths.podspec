Pod::Spec.new do |s|
  s.name             = 'lucia_paths'
  s.version          = '0.8.0'
  s.summary          = 'The app\'s own data and cache folders, for Lucia.'
  s.description      = <<-DESC
Finds Application Support and Caches for Lucia, with no dependencies beyond Flutter.
                       DESC
  s.homepage         = 'https://pub.dev/packages/lucia_paths'
  s.license          = { :type => 'Proprietary', :text => 'See the lucia_paths package.' }
  s.author           = { 'Lucia' => 'https://pub.dev/packages/lucia' }
  s.source           = { :path => '.' }
  s.source_files = 'lucia_paths/Sources/lucia_paths/**/*.swift'
  s.dependency 'Flutter'
  s.platform = :ios, '15.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'

  s.resource_bundles = {'lucia_paths_privacy' => ['lucia_paths/Sources/lucia_paths/PrivacyInfo.xcprivacy']}
end
