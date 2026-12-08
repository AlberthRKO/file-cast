Pod::Spec.new do |s|
  s.name             = 'evidence_storage_platform'
  s.version          = '0.1.0'
  s.summary          = 'Medición del volumen privado de File Cast.'
  s.description      = 'Medición de capacidad para operaciones de evidencias.'
  s.homepage         = 'https://example.invalid/file-cast'
  s.license          = { :type => 'Proprietary' }
  s.author           = { 'File Cast' => 'File Cast' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '14.0'
  s.swift_version    = '5.9'
  s.resource_bundles = { 'evidence_storage_platform_privacy' => ['PrivacyInfo.xcprivacy'] }
end
