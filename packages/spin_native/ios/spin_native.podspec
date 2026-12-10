Pod::Spec.new do |s|
  s.name             = 'spin_native'
  s.version          = '0.1.0'
  s.summary          = 'Spin ve hiz cekirdegi'
  s.homepage         = 'https://example.com'
  s.license          = { :type => 'MIT' }
  s.author           = { 'spin' => 'spin@example.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*.{h,cpp,swift}'
  s.public_header_files = 'Classes/spincore.h'
  s.dependency 'Flutter'
  s.platform         = :ios, '13.0'
  s.swift_version    = '5.0'
  s.libraries        = 'c++'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
    'CLANG_CXX_LIBRARY' => 'libc++',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386'
  }
end
