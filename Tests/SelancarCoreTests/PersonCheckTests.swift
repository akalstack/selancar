import Foundation
import Testing

@testable import SelancarCore

@Suite struct PersonCheckTests {
    @Test(arguments: [
        ("https://www.google.com/recaptcha/api2/anchor?ar=1", PersonCheck.reCAPTCHA),
        ("https://www.recaptcha.net/recaptcha/enterprise/bframe?k=1", .reCAPTCHA),
        ("https://newassets.hcaptcha.com/captcha/v1/abc/static/hcaptcha.html#frame=challenge", .hCaptcha),
        ("https://challenges.cloudflare.com/cdn-cgi/challenge-platform/h/b/turnstile", .cloudflare),
        ("https://abc.captcha.awswaf.com/abc/captcha.js", .awsWAF),
        ("https://client-api.arkoselabs.com/fc/gc", .arkose),
    ]) func `a frame of a maker is known by its address`(address: String, maker: PersonCheck) throws {
        #expect(PersonCheck(frame: try #require(URL(string: address))) == maker)
    }

    @Test(arguments: [
        "https://www.google.com/maps/embed", "https://hcaptcha.com.evil.example/captcha", "https://nothcaptcha.com/",
        "https://evil.example/recaptcha/api2/bframe", "https://cloudflare.com/", "about:blank", "data:text/html,recaptcha",
    ]) func `no other frame passes for one`(address: String) throws {
        #expect(PersonCheck(frame: try #require(URL(string: address))) == nil)
    }
}
