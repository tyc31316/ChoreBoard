import FirebaseCore
import SwiftUI

@main struct ChoreBoardApp: App {
    @State private var model = AppModel.launch()

    var body: some Scene {
        WindowGroup {
            // 單元測試只需要一個空的 app 當宿主
            if NSClassFromString("XCTestCase") == nil {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-crop") {
                    PhotoCropper(image: Crop.prepare(UIImage(resource: .logo))) { _ in }
                } else {
                    RootView().environment(model)
                        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-dark") ? .dark : nil)
                }
                #else
                RootView().environment(model)
                #endif
            }
        }
    }
}

extension AppModel {
    /// 有 GoogleService-Info.plist 就和家人同步；沒有就是試用模式，資料只存在這台裝置
    static func launch() -> AppModel {
        #if DEBUG
        if let demo = Demo.modelForUITests() { return demo }
        #endif
        if NSClassFromString("XCTestCase") == nil,
           let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
           let options = FirebaseOptions(contentsOfFile: path) {
            return AppModel(store: FirebaseStore(options: options))
        }
        return AppModel(store: LocalStore())
    }
}
