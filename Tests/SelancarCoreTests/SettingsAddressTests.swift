import Foundation
import SelancarCore
import Testing

struct SettingsAddressTests {
    @Test func `Settings has an address, and no site can be taken for it`() {
        let address = SettingsAddress.of("tabs")
        #expect(SettingsAddress.page(in: address) == "tabs" && address.isSettings)
        #expect(SettingsAddress.page(in: URL(string: "selancar:settings")) == "")
        for other in ["https://settings/tabs", "selancar:settingsx/tabs", "https://a.example/selancar:settings/tabs"] {
            #expect(URL(string: other)?.isSettings == false, "\(other)")
        }
        #expect(SettingsAddress.page(in: nil) == nil)
    }

    @Test func `nothing that is kept for sites keeps Settings`() {
        let address = SettingsAddress.of("passwords")
        #expect(!History.remembers(address) && address.host() == nil && SiteRules.origin(address) == nil)
    }

    @Test(arguments: [
        ("chrome://settings/searchEngines", SettingsPlace.search), ("chrome://settings/clearBrowserData", .privacy),
        ("chrome://settings/downloads", .downloads), ("chrome://extensions/?id=abc", .extensions),
        ("chrome://password-manager/passwords", .passwords),
    ]) func `what Selancar does itself is found in its own Settings`(address: String, place: SettingsPlace) {
        #expect(EngineSettingsAddress.place(in: URL(string: address)) == place)
    }

    @Test(arguments: [
        "chrome://settings/privacy", "chrome://settings/content/notifications", "chrome://certificate-manager",
        "https://settings/passwords", "https://extensions/",
    ]) func `everything else stays where it is`(address: String) {
        #expect(EngineSettingsAddress.place(in: URL(string: address)) == nil)
    }
}
