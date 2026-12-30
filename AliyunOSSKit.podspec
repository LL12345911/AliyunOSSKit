Pod::Spec.new do |s|
  s.name             = 'AliyunOSSKit'
  s.version          = '0.1.0'
  s.summary          = '阿里云 OSS 上传组件库：批量上传、分片、去重、重试与水印接入。'
  s.description      = <<-DESC
AliyunOSSKit 从 CarolKit 中独立出来的阿里云 OSS 上传组件。
提供 AliyunOSSManager / AliyunOSSFileRequest / AliyunOSSUploadTask / AliyunOSSUploadEngine
与 AliyunOSSConfiguration 配置注入；AccessKey、Endpoint、Bucket、域名与账号信息一律由宿主注入，
库内不内置任何密钥与业务配置。
  DESC
  s.homepage         = 'https://github.com/LL12345911/AliyunOSSKit'
  s.license          = { :type => 'MIT', :file => 'LICENSE' }
  s.author           = { 'Carol iOS Team' => 'ios@caroltech.cn' }
  s.source           = { :git => 'https://github.com/LL12345911/AliyunOSSKit.git', :tag => s.version.to_s }
  s.ios.deployment_target = '15.0'
  s.requires_arc     = true

  s.source_files        = 'Sources/AliyunOSS/**/*.{h,m}',
                          'Sources/Private/**/*.{h,m}'
  s.public_header_files = 'Sources/AliyunOSS/**/*.h'
  s.private_header_files = 'Sources/Private/**/*.h'
  s.resource_bundles = {
    'AliyunOSSKit' => ['Resources/PrivacyInfo.xcprivacy']
  }
  s.dependency 'AliyunOSSiOS'
  s.frameworks = 'Foundation', 'UIKit', 'Photos', 'PhotosUI', 'AVFoundation'
end
