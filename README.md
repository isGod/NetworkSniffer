# NetworkSniffer

Lightweight iOS DEBUG network sniffer for `URLSession` (works with Moya / Alamofire).

- Intercepts HTTP(S) via `URLProtocol` + configuration swizzle  
- In-memory request log with search / category filter  
- Built-in panel: SF Symbol nav, capsule search, detail + cURL export  
- Zero third-party dependencies  

## Requirements

- iOS 13.0+
- Swift 5.0+
- Xcode 13+

## Installation

### CocoaPods

```ruby
pod 'NetworkSniffer'
```

Debug-only (recommended):

```ruby
pod 'NetworkSniffer', :configurations => ['Debug']
```

Until the pod is on Trunk, use Git:

```ruby
pod 'NetworkSniffer', :git => 'https://github.com/isGod/NetworkSniffer.git', :tag => '0.1.1'
```

Local path (this monorepo):

```ruby
pod 'NetworkSniffer', :path => 'LocalPods/NetworkSniffer', :configurations => ['Debug']
```

Then:

```bash
pod install
```

### Swift Package Manager

```
https://github.com/isGod/NetworkSniffer.git
```

## Usage

```swift
#if DEBUG
import NetworkSniffer

func setupNetworkSniffer() {
    NetworkSniffer.shared.categories = [
        NetworkSnifferCategory(id: "api", title: "API") { url in
            (url.host ?? "").contains("api.example.com")
        },
        NetworkSnifferCategory(id: "cdn", title: "CDN") { url in
            (url.host ?? "").contains("cdn.example.com")
        }
    ]
    // Call before the first URLSession / Moya Provider is created.
    NetworkSniffer.start()
}

func openNetworkPanel(from navigationController: UINavigationController?) {
    navigationController?.pushViewController(NetworkSnifferViewController(), animated: true)
}
#endif
```

## Publish to CocoaPods Trunk (`pod search`)

`pod search NetworkSniffer` only works after the pod is on [CocoaPods Trunk](https://guides.cocoapods.org/making/getting-setup-with-trunk.html).

```bash
# 1. Register / login (once)
pod trunk register you@email.com 'Your Name' --description='mac'
# confirm email, then:
pod trunk me

# 2. Validate locally
pod lib lint NetworkSniffer.podspec --allow-warnings

# 3. Tag & push GitHub
git add .
git commit -m "Release 0.1.0"
git tag 0.1.0
git push origin main --tags

# 4. Publish
pod trunk push NetworkSniffer.podspec --allow-warnings

# 5. Search (may take a few minutes to index)
pod search NetworkSniffer
```

## License

MIT. See [LICENSE](LICENSE).
