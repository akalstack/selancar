import Foundation

/// Sites where most is at stake, so Selancar signs in for AI there only once at a time, after the person confirmed it.
///
/// The list lies in the app and is asked here, so nobody hears which site it was. It has well-known ones and cannot have all.
/// An entry counts for itself and everything below it, never for a name that only looks like it.
public enum DelicateSites {
    public static func has(_ url: URL?) -> Bool {
        guard var host = url?.host()?.lowercased() else { return false }
        // "bank.example." is the same place as "bank.example".
        while host.hasSuffix(".") { host.removeLast() }
        var rest = Substring(host)
        while true {
            if all.contains(String(rest)) { return true }
            guard let dot = rest.firstIndex(of: ".") else { return false }
            rest = rest[rest.index(after: dot)...]
        }
    }

    static let all = Set(
        [money, mail, accounts, companies].flatMap { $0.split(whereSeparator: \.isWhitespace).map(String.init) })

    /// Banks, payment, trading and taxes. Only banks get an address that ends in ".bank".
    private static let money = """
        bank bank.in
        klikbca.com bca.co.id mybca.bca.co.id bankmandiri.co.id bankmandiri.com bri.co.id bni.co.id btn.co.id cimbniaga.co.id
        danamon.co.id danamonline.com permatabank.com permatanet.com ocbc.id ocbcnisp.com maybank.co.id panin.co.id btpn.com jenius.com
        jago.com bankbsi.co.id megasyariah.co.id bankmega.com seabank.co.id allobank.com blubybcadigital.id superbank.id
        dana.id ovo.id gopay.co.id linkaja.id flip.id midtrans.com xendit.co doku.com bibit.id stockbit.com ajaib.co.id
        indodax.com pluang.com pajak.go.id
        dbs.com dbs.com.sg posb.com.sg uob.com.sg uobgroup.com ocbc.com maybank2u.com.my cimbclicks.com.my trustbank.sg
        chase.com bankofamerica.com wellsfargo.com citi.com citibank.com capitalone.com usbank.com pnc.com truist.com tdbank.com
        ally.com discover.com americanexpress.com navyfederal.org schwab.com fidelity.com vanguard.com etrade.com
        interactivebrokers.com robinhood.com sofi.com chime.com
        hsbc.com hsbc.co.uk barclays.co.uk lloydsbank.com lloydsbank.co.uk natwest.com rbs.co.uk santander.co.uk santander.com
        halifax.co.uk halifax-online.co.uk nationwide.co.uk monzo.com starlingbank.com
        deutsche-bank.de commerzbank.de sparkasse.de dkb.de ing.de ing.nl ing.com n26.com comdirect.de postbank.de volksbank.de
        rabobank.nl abnamro.nl bunq.com bnpparibas.net bnpparibas.com credit-agricole.fr societegenerale.fr labanquepostale.fr
        boursorama.com boursobank.com unicredit.it intesasanpaolo.com bbva.es bbva.com caixabank.es ubs.com
        rbcroyalbank.com royalbank.com td.com scotiabank.com bmo.com cibc.com tangerine.ca
        commbank.com.au westpac.com.au anz.com anz.com.au nab.com.au
        hdfcbank.com icicibank.com onlinesbi.sbi axisbank.com kotak.com
        paypal.com stripe.com wise.com revolut.com venmo.com cash.app square.com squareup.com payoneer.com skrill.com klarna.com
        adyen.com alipay.com westernunion.com paytm.com razorpay.com
        coinbase.com binance.com kraken.com crypto.com bitstamp.net gemini.com okx.com bybit.com tokocrypto.com
        irs.gov intuit.com xero.com
        """

    /// Whoever reads the mail can ask every other site for a new password.
    private static let mail = """
        gmail.com outlook.com hotmail.com live.com office.com office365.com
        yahoo.com yahoo.co.jp yahoo.co.uk aol.com proton.me protonmail.com tuta.com tutanota.com fastmail.com hey.com
        zoho.com zoho.eu zoho.in gmx.net gmx.de gmx.com web.de mail.com mail.de posteo.de mailbox.org t-online.de
        mail.ru yandex.com yandex.ru qq.com 163.com naver.com daum.net icloud.com me.com titan.email
        """

    /// What signs in elsewhere, or keeps the passwords.
    private static let accounts = """
        google.com apple.com microsoft.com microsoftonline.com facebook.com github.com gitlab.com bitbucket.org atlassian.com
        okta.com oktapreview.com okta-emea.com auth0.com onelogin.com duosecurity.com pingidentity.com pingone.com pingone.eu
        jumpcloud.com rippling.com amazoncognito.com cyberark.cloud
        1password.com 1password.eu 1password.ca bitwarden.com bitwarden.eu lastpass.com dashlane.com keepersecurity.com
        keepersecurity.eu nordpass.com authy.com
        """

    /// Servers, names of sites, shops and pay of a company.
    private static let companies = """
        aws.amazon.com awsapps.com azure.com cloudflare.com digitalocean.com linode.com hetzner.com hetzner.cloud ovh.com ovhcloud.com
        vultr.com heroku.com vercel.com netlify.com render.com fly.io supabase.com
        godaddy.com namecheap.com gandi.net porkbun.com name.com hover.com ionos.com ionos.de hostinger.com hostinger.co.id
        niagahoster.co.id domainesia.com rumahweb.com squarespace.com
        shopify.com myshopify.com salesforce.com force.com workday.com myworkday.com adp.com gusto.com deel.com bamboohr.com
        mekari.com talenta.co netsuite.com sap.com sapsf.com oraclecloud.com
        """
}
