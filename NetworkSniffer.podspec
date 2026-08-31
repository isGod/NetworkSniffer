Pod::Spec.new do |s|
  s.name             = 'NetworkSniffer'
  s.version          = '0.1.1'
  s.summary          = 'Lightweight DEBUG network sniffer for URLSession on iOS.'
  s.description      = <<-DESC
    Intercepts URLSession traffic (including Moya / Alamofire) via URLProtocol,
    keeps an in-memory request log, and ships a ready-to-use debug panel with
    search, category filters, cURL export, and SF Symbol navigation.
  DESC
  s.homepage         = 'https://github.com/isGod/NetworkSniffer'
  s.license          = { :type => 'MIT', :file => 'LICENSE' }
  s.author           = { 'zL' => 'https://github.com/isGod' }
  s.social_media_url = 'https://github.com/isGod'

  s.platform         = :ios, '13.0'
  s.swift_versions   = ['5.0', '5.5', '5.7', '5.9']
  s.source           = { :git => 'https://github.com/isGod/NetworkSniffer.git', :tag => s.version.to_s }

  s.source_files     = 'Sources/NetworkSniffer/**/*.swift'
  s.frameworks       = 'Foundation', 'UIKit'
  s.requires_arc     = true
end
