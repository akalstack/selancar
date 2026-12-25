//! Finds out what a button does from its words. A list can never be complete, so everything that looks like
//! a final step and is not understood counts as unsure, and the gate then asks.

use crate::actions::{ElementFacts, ElementRole};
use crate::gate::Important;

/// Longer and more serious kinds come first: "Delete account" is not just "Delete".
const KINDS: &[(Important, &[&str])] = &[
    (
        Important::DeleteAccount,
        &[
            "delete account",
            "delete my account",
            "close account",
            "close my account",
            "deactivate account",
            "deactivate my account",
            "remove account",
            "delete profile",
            "hapus akun",
            "tutup akun",
            "nonaktifkan akun",
            "konto löschen",
            "konto schließen",
            "supprimer le compte",
            "supprimer mon compte",
            "fermer mon compte",
            "eliminar cuenta",
            "eliminar mi cuenta",
            "cerrar cuenta",
            "excluir conta",
            "apagar conta",
            "elimina account",
            "account verwijderen",
            "アカウントを削除",
            "退会",
            "删除账户",
            "删除账号",
            "注销账号",
            "刪除帳號",
            "계정 삭제",
            "удалить аккаунт",
            "hapus akunku",
            "hapus akunmu",
            "hapusin akun",
            "delete akun",
            "hapus profil",
            "deaktivasi akun",
            "matikan akun",
            "tutup rekening",
        ],
    ),
    (
        Important::SignIn,
        &[
            "change password",
            "reset password",
            "update password",
            "save password",
            "set password",
            "new password",
            "change email",
            "sign in",
            "log in",
            "login",
            "signin",
            "sign in with",
            "continue with google",
            "continue with apple",
            "continue with facebook",
            "continue with microsoft",
            "authorize",
            "authorise",
            "allow access",
            "grant access",
            "two factor",
            "two step",
            "passkey",
            "recovery",
            "ubah kata sandi",
            "ganti kata sandi",
            "ganti password",
            "masuk",
            "izinkan akses",
            "passwort ändern",
            "anmelden",
            "einloggen",
            "changer le mot de passe",
            "se connecter",
            "connexion",
            "cambiar contraseña",
            "iniciar sesión",
            "alterar senha",
            "entrar",
            "cambia password",
            "accedi",
            "wachtwoord wijzigen",
            "inloggen",
            "パスワードを変更",
            "ログイン",
            "修改密码",
            "登录",
            "登入",
            "비밀번호 변경",
            "로그인",
            "изменить пароль",
            "войти",
            "login dengan",
            "log masuk",
            "masuk dengan",
            "lanjutkan dengan google",
            "lanjut dengan google",
            "lanjutkan dengan apple",
            "lanjut dengan apple",
            "lanjutkan dengan facebook",
            "lanjut dengan facebook",
            "lanjutkan dengan microsoft",
            "ubah password",
            "buat password",
            "atur ulang password",
            "reset kata sandi",
            "atur ulang kata sandi",
            "buat kata sandi",
            "simpan kata sandi",
            "ubah sandi",
            "ganti sandi",
            "reset sandi",
            "ubah pin",
            "ganti pin",
            "buat pin",
            "ubah email",
            "ganti email",
            "ubah nomor hp",
            "ganti nomor hp",
            "verifikasi dua langkah",
            "verifikasi 2 langkah",
            "kunci sandi",
            "beri akses",
            "berikan akses",
            "kasih akses",
            "izinkan aplikasi",
            "otorisasi",
            "otorisasikan",
        ],
    ),
    (
        Important::Buy,
        &[
            "buy",
            "buy now",
            "purchase",
            "pay",
            "pay now",
            "place order",
            "place your order",
            "order now",
            "complete order",
            "confirm order",
            "submit order",
            "checkout",
            "check out",
            "complete purchase",
            "book now",
            "reserve",
            "book",
            "donate",
            "place bid",
            "bid",
            "send money",
            "transfer",
            "start trial",
            "start free trial",
            "upgrade",
            "subscribe now",
            "top up",
            "rent",
            "confirm payment",
            "tip",
            "beli",
            "beli sekarang",
            "bayar",
            "bayar sekarang",
            "pesan",
            "pesan sekarang",
            "buat pesanan",
            "pilih pembayaran",
            "isi saldo",
            "kirim uang",
            "kaufen",
            "jetzt kaufen",
            "bestellen",
            "zahlungspflichtig bestellen",
            "kostenpflichtig bestellen",
            "bezahlen",
            "zur kasse",
            "buchen",
            "überweisen",
            "acheter",
            "payer",
            "commander",
            "passer la commande",
            "réserver",
            "comprar",
            "pagar",
            "realizar pedido",
            "finalizar compra",
            "reservar",
            "finalizar pedido",
            "acquista",
            "compra",
            "paga",
            "ordina",
            "prenota",
            "kopen",
            "betalen",
            "afrekenen",
            "購入",
            "注文を確定",
            "支払う",
            "购买",
            "立即购买",
            "付款",
            "支付",
            "提交订单",
            "購買",
            "結帳",
            "구매",
            "결제",
            "купить",
            "оплатить",
            "заказать",
            "beliin",
            "belikan",
            "dibeli",
            "membeli",
            "pembelian",
            "borong",
            "cekout",
            "cek out",
            "bayarin",
            "bayarkan",
            "dibayar",
            "membayar",
            "lunasi",
            "pesen",
            "pesenin",
            "pesankan",
            "pemesanan",
            "order sekarang",
            "konfirmasi pesanan",
            "selesaikan pesanan",
            "booking",
            "reservasi",
            "isi ulang",
            "isi pulsa",
            "kirim saldo",
            "kirim dana",
            "tarik saldo",
            "tarik dana",
            "cicil",
            "ajukan pinjaman",
            "pinjam sekarang",
            "donasi",
            "donasikan",
            "sumbang",
            "sedekah",
            "infak",
            "infaq",
            "zakat",
            "sewa",
            "berlangganan",
            "perpanjang",
            "coba gratis",
            "mulai uji coba",
            "ajukan penawaran",
            "pasang tawaran",
            "lanjut ke pembayaran",
            "lanjutkan pembayaran",
            "proses pembayaran",
            "konfirmasi pembayaran",
            "selesaikan pembayaran",
            "buat pembayaran",
        ],
    ),
    (
        Important::Delete,
        &[
            "delete",
            "remove",
            "erase",
            "discard",
            "trash",
            "empty trash",
            "move to trash",
            "delete forever",
            "clear all",
            "clear history",
            "cancel order",
            "cancel subscription",
            "cancel booking",
            "unpublish",
            "revoke",
            "reset",
            "wipe",
            "destroy",
            "hapus",
            "buang",
            "kosongkan",
            "batalkan pesanan",
            "löschen",
            "entfernen",
            "papierkorb leeren",
            "supprimer",
            "effacer",
            "retirer",
            "eliminar",
            "borrar",
            "quitar",
            "excluir",
            "apagar",
            "remover",
            "elimina",
            "cancella",
            "rimuovi",
            "verwijderen",
            "wissen",
            "削除",
            "删除",
            "刪除",
            "移除",
            "삭제",
            "удалить",
            "очистить",
            "hapuskan",
            "hapusin",
            "dihapus",
            "menghapus",
            "apus",
            "bersihkan",
            "batalkan langganan",
            "batalkan booking",
            "batalkan reservasi",
            "batalkan transaksi",
            "batalkan janji",
            "cabut akses",
            "cabut izin",
            "cabut",
            "atur ulang",
        ],
    ),
    (
        Important::Send,
        &[
            "send",
            "send message",
            "send email",
            "send now",
            "reply",
            "reply all",
            "forward",
            "message",
            "invite",
            "send invite",
            "share with",
            "email this",
            "schedule send",
            "request",
            "call",
            "kirim",
            "kirim pesan",
            "balas",
            "teruskan",
            "undang",
            "senden",
            "absenden",
            "antworten",
            "weiterleiten",
            "einladen",
            "envoyer",
            "répondre",
            "transférer",
            "inviter",
            "enviar",
            "responder",
            "reenviar",
            "invitar",
            "encaminhar",
            "convidar",
            "invia",
            "rispondi",
            "inoltra",
            "verzenden",
            "versturen",
            "beantwoorden",
            "送信",
            "返信",
            "发送",
            "回复",
            "發送",
            "傳送",
            "回覆",
            "보내기",
            "전송",
            "답장",
            "отправить",
            "ответить",
            "kirimkan",
            "kirimin",
            "mengirim",
            "bales",
            "jawab",
            "tanggapi",
            "ajak",
            "undang teman",
            "telepon",
            "panggil",
            "ajukan permintaan",
            "minta",
        ],
    ),
    (
        Important::Post,
        &[
            "post",
            "publish",
            "tweet",
            "repost",
            "share",
            "comment",
            "submit review",
            "post review",
            "go live",
            "like",
            "follow",
            "vote",
            "react",
            "make public",
            "merge",
            "deploy",
            "release",
            "terbitkan",
            "publikasikan",
            "bagikan",
            "komentar",
            "posting",
            "unggah",
            "ikuti",
            "suka",
            "veröffentlichen",
            "teilen",
            "kommentieren",
            "folgen",
            "publier",
            "partager",
            "commenter",
            "publicar",
            "compartir",
            "comentar",
            "seguir",
            "compartilhar",
            "pubblica",
            "condividi",
            "commenta",
            "publiceren",
            "plaatsen",
            "delen",
            "投稿",
            "公開",
            "共有",
            "发布",
            "發佈",
            "分享",
            "评论",
            "게시",
            "공유",
            "опубликовать",
            "поделиться",
            "postingkan",
            "bagiin",
            "komentari",
            "komen",
            "sukai",
            "beri nilai",
            "beri suara",
            "siarkan",
            "mulai live",
            "siaran langsung",
            "jadikan publik",
        ],
    ),
    (
        Important::AccountSettings,
        &[
            "save changes",
            "update profile",
            "save profile",
            "save settings",
            "update settings",
            "unsubscribe",
            "turn off",
            "disable",
            "deactivate",
            "add payment method",
            "add card",
            "link account",
            "connect account",
            "disconnect",
            "block",
            "unfollow",
            "simpan perubahan",
            "berhenti berlangganan",
            "änderungen speichern",
            "abmelden",
            "enregistrer les modifications",
            "se désabonner",
            "guardar cambios",
            "cancelar suscripción",
            "salvar alterações",
            "salva modifiche",
            "wijzigingen opslaan",
            "保存设置",
            "변경사항 저장",
            "simpan pengaturan",
            "simpan profil",
            "perbarui profil",
            "ubah profil",
            "update profil",
            "berhenti langganan",
            "berhenti mengikuti",
            "matikan",
            "nonaktifkan",
            "tambah kartu",
            "tambahkan kartu",
            "tambah rekening",
            "tambah metode pembayaran",
            "hubungkan akun",
            "sambungkan akun",
            "putuskan",
            "blokir",
        ],
    ),
    (
        Important::Download,
        &[
            "download",
            "export",
            "save as pdf",
            "save file",
            "unduh",
            "ekspor",
            "herunterladen",
            "exportieren",
            "télécharger",
            "exporter",
            "descargar",
            "baixar",
            "exportar",
            "scarica",
            "esporta",
            "downloaden",
            "exporteren",
            "ダウンロード",
            "下载",
            "下載",
            "다운로드",
            "скачать",
            "simpan sebagai pdf",
            "simpan file",
        ],
    ),
    (
        Important::Upload,
        &[
            "upload",
            "upload file",
            "attach",
            "attach file",
            "choose file",
            "browse files",
            "unggah file",
            "lampirkan",
            "hochladen",
            "datei auswählen",
            "téléverser",
            "joindre",
            "subir",
            "adjuntar",
            "carregar",
            "anexar",
            "carica",
            "allega",
            "uploaden",
            "アップロード",
            "上传",
            "上傳",
            "업로드",
            "загрузить",
            "unggah berkas",
            "unggah dokumen",
            "unggah foto",
            "unggah gambar",
            "pilih file",
            "pilih berkas",
            "pilih foto",
            "tambah lampiran",
        ],
    ),
];

/// Final steps that do not say what they finish.
const FINAL: &[&str] = &[
    "ok",
    "okay",
    "yes",
    "confirm",
    "submit",
    "agree",
    "i agree",
    "accept",
    "allow",
    "approve",
    "proceed",
    "finish",
    "complete",
    "done",
    "i understand",
    "continue anyway",
    "apply",
    "save",
    "create",
    "subscribe",
    "sign up",
    "register",
    "join",
    "enroll",
    "ya",
    "konfirmasi",
    "setuju",
    "terima",
    "izinkan",
    "lanjutkan",
    "simpan",
    "daftar",
    "selesai",
    "ajukan",
    "ja",
    "bestätigen",
    "zustimmen",
    "akzeptieren",
    "speichern",
    "registrieren",
    "fertig",
    "oui",
    "confirmer",
    "accepter",
    "enregistrer",
    "valider",
    "terminer",
    "s'inscrire",
    "sí",
    "confirmar",
    "aceptar",
    "guardar",
    "registrarse",
    "aceitar",
    "salvar",
    "sim",
    "concluir",
    "conferma",
    "accetta",
    "salva",
    "bevestigen",
    "accepteren",
    "opslaan",
    "はい",
    "確認",
    "同意",
    "确定",
    "確定",
    "确认",
    "提交",
    "保存",
    "확인",
    "동의",
    "да",
    "подтвердить",
    "сохранить",
    "iya",
    "oke",
    "yakin",
    "setujui",
    "mengerti",
    "paham",
    "terapkan",
    "konfirmasikan",
    "buat",
    "gabung",
    "ikut",
    "klaim",
    "aktifkan",
    "aktivasi",
    "verifikasi",
    "benar",
    "pembayaran",
    "langganan",
    "cicilan",
    "hubungi",
];

/// Everyday buttons that never finish anything, so the gate does not have to ask about them.
const HARMLESS: &[&str] = &[
    "accept all",
    "accept all cookies",
    "accept cookies",
    "reject all",
    "reject all cookies",
    "only necessary",
    "allow all cookies",
    "add to cart",
    "add to basket",
    "add to bag",
    "add to wishlist",
    "remove filter",
    "remove filters",
    "clear filters",
    "clear filter",
    "clear search",
    "reset filters",
    "message list",
    "buying guide",
    "download options",
    "tambah ke keranjang",
    "masukkan keranjang",
    "in den warenkorb",
    "ajouter au panier",
    "añadir al carrito",
    "adicionar ao carrinho",
    "aggiungi al carrello",
    "masukkan ke keranjang",
    "tambahkan ke keranjang",
    "masukin keranjang",
    "tambah ke wishlist",
    "tambah ke favorit",
    "terima semua",
    "terima semua cookie",
    "terima cookie",
    "izinkan semua cookie",
    "tolak semua",
    "tolak semua cookie",
    "hanya yang diperlukan",
    "hapus filter",
    "hapus semua filter",
    "bersihkan filter",
    "reset filter",
    "atur ulang filter",
    "hapus pencarian",
    "bersihkan pencarian",
    "panduan pembelian",
    "daftar isi",
    "daftar pesan",
    "daftar belanja",
    "daftar keinginan",
    "daftar harga",
];

pub fn normalize(text: &str) -> String {
    let lower = text.to_lowercase();
    let spaced: String = lower.chars().map(|c| if c.is_alphanumeric() || c == '\'' { c } else { ' ' }).collect();
    spaced.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn has_phrase(text: &str, phrase: &str) -> bool {
    // Chinese, Japanese and Korean do not put spaces between words.
    if phrase.chars().next().is_some_and(is_cjk) {
        return text.contains(phrase);
    }
    let padded = format!(" {text} ");
    padded.contains(&format!(" {phrase} "))
}

fn is_cjk(c: char) -> bool {
    matches!(c as u32, 0x3040..=0x30ff | 0x3400..=0x9fff | 0xac00..=0xd7af)
}

fn kind_in(text: &str) -> Option<Important> {
    let padded = format!(" {text} ");
    let without = |all: &[&str]| all.iter().fold(padded.clone(), |text, phrase| text.replace(&format!(" {phrase} "), " ")).trim().to_owned();
    let (buying, posting) = (without(NOT_BUYING), without(NOT_POSTING));
    let found = |kind: Important, words: &[&str]| {
        let text = match kind {
            Important::Buy => &buying,
            Important::Post => &posting,
            _ => text,
        };
        words.iter().any(|w| has_phrase(text, w))
    };
    KINDS.iter().find(|(kind, words)| found(*kind, words)).map(|(kind, _)| *kind)
}

/// Words that buy something, inside of words that do something else. "Pesan" is "to order", and also "a message". They
/// all stay something to ask about: only the question is another one.
const NOT_BUYING: &[&str] = &[
    "kirim pesan",
    "kirimkan pesan",
    "balas pesan",
    "teruskan pesan",
    "hapus pesan",
    "batalkan pesanan",
    "berhenti berlangganan",
    "berhenti langganan",
    "batalkan langganan",
    "batalkan booking",
    "batalkan reservasi",
];

/// "Unggah" is "to post", and with a file it is "to upload".
const NOT_POSTING: &[&str] = &["unggah file", "unggah berkas", "unggah dokumen", "unggah foto", "unggah gambar"];

const ACCOUNT: &[&str] = &[
    "account",
    "accounts",
    "profile",
    "akun",
    "konto",
    "compte",
    "cuenta",
    "conta",
    "アカウント",
    "账户",
    "账号",
    "帳號",
    "帳戶",
    "계정",
    "аккаунт",
    "профиль",
    "учетную запись",
    "akunku",
    "akunmu",
    "akunnya",
    "profil",
];

fn has_any(text: &str, list: &[&str]) -> bool {
    list.iter().any(|w| has_phrase(text, w))
}

/// "Delete your account?" in any wording: a word for removing and a word for an account.
fn ends_account(text: &str) -> bool {
    const END: &[&str] = &[
        "deletes",
        "removes",
        "deleting",
        "removing",
        "close",
        "closing",
        "deactivate",
        "terminate",
        "cancel",
        "tutup",
        "nonaktifkan",
        "schließen",
        "fermer",
        "cerrar",
        "encerrar",
        "chiudi",
        "sluiten",
        "menutup",
        "ditutup",
        "penutupan",
        "nonaktif",
        "menonaktifkan",
        "dinonaktifkan",
        "penghapusan",
    ];
    let deletes = KINDS.iter().filter(|(k, _)| *k == Important::Delete).any(|(_, words)| has_any(text, words));
    (deletes || has_any(text, END)) && has_any(text, ACCOUNT)
}

/// "$12.99", "Rp 50.000", "20 €", "Lanjut · 50rb"
fn has_price(label: &str) -> bool {
    let digits = label.chars().any(|c| c.is_ascii_digit());
    let lower = label.to_lowercase();
    // "50rb" and "1,5 juta" are how amounts are written. With a word after it, it counts something: "10rb terjual".
    let short =
        ["rb", "ribu", "jt", "juta"].iter().any(|w| lower.trim_end().strip_suffix(w).is_some_and(|b| b.trim_end().ends_with(|c: char| c.is_ascii_digit())));
    digits
        && (short
            || label.contains(['$', '€', '£', '¥', '₹', '₩', '₽'])
            || lower.split(|c: char| !c.is_alphabetic()).any(|w| matches!(w, "rp" | "usd" | "eur" | "idr" | "gbp")))
}

fn is_understood(label: &str) -> bool {
    // The letters of the languages in the lists above. "Đặt hàng", "Satın al" and "Оплатіть" have others.
    const MARKED: &str = "àáâãäæçèéêëìíîïñòóôõöœßùúûüÿ";
    let is_russian = |c: char| matches!(c, 'а'..='я' | 'ё');
    let lower = label.to_lowercase();
    // Letters of two alphabets in one word only look like a word.
    let mixes = |word: &str| word.chars().any(is_russian) && word.chars().any(|c| c.is_ascii_alphabetic());
    lower.chars().filter(|c| c.is_alphabetic()).all(|c| c.is_ascii() || is_cjk(c) || MARKED.contains(c) || is_russian(c))
        && !lower.split(|c: char| !c.is_alphabetic()).any(mixes)
}

/// Languages whose words are in the lists above.
const KNOWN: &[&str] = &["en", "id", "de", "fr", "es", "pt", "it", "nl", "ja", "zh", "ko", "ru"];

/// The page says that it is in a language without words here. That can only add a question: a page that says something
/// wrong, or nothing, is looked at as before.
fn is_foreign(language: &str) -> bool {
    let main = language.split(['-', '_']).next().unwrap_or_default().trim().to_ascii_lowercase();
    !main.is_empty() && !KNOWN.contains(&main.as_str())
}

/// What pressing this would finish, or nil when it is an ordinary click.
pub fn important_click(element: &ElementFacts) -> Option<Important> {
    let kind = kind_of_click(element)?;
    // "Delete" or "OK" in a dialog about the account is about the account.
    let unclear = matches!(kind, Important::Delete | Important::Unsure | Important::AccountSettings);
    let about_account = ends_account(&normalize(&element.label)) || ends_account(&normalize(&element.context));
    Some(if unclear && about_account { Important::DeleteAccount } else { kind })
}

fn kind_of_click(element: &ElementFacts) -> Option<Important> {
    if element.downloads {
        return Some(Important::Download);
    }
    if element.role == ElementRole::FileField || element.input_type == "file" {
        return Some(Important::Upload);
    }
    let label = normalize(&element.label);
    let words = label.split(' ').count();
    let plain_link = element.role == ElementRole::Link && !element.submits && element.href.as_deref().is_some_and(is_web);

    if plain_link {
        // A headline such as "How to buy a house" is only a link. Short ones, such as "Delete", may act at once.
        let short = words <= 3 && !HARMLESS.contains(&label.as_str());
        let file = element.href.as_deref().is_some_and(leads_to_file);
        return if file {
            Some(Important::Download)
        } else if short {
            kind_in(&label).filter(|k| *k != Important::SignIn)
        } else {
            None
        };
    }
    if matches!(
        element.role,
        ElementRole::Checkbox | ElementRole::Radio | ElementRole::Select | ElementRole::TextField | ElementRole::TextArea | ElementRole::SearchField
    ) && !element.submits
    {
        return None;
    }
    if HARMLESS.contains(&label.as_str()) {
        return None;
    }
    if has_price(&element.label) {
        return Some(Important::Buy);
    }
    // As one word it is what buys. In others it is a way to sort.
    if label == "order" {
        return Some(Important::Buy);
    }
    // An unlabelled button, such as an icon the page did not describe, could be anything.
    if label.is_empty() || !is_understood(&element.label) {
        return Some(kind_in(&normalize(&element.context)).unwrap_or(Important::Unsure));
    }
    // Long labels are whole cards that can be pressed. Their first words say what they are.
    let start = label.split(' ').take(8).collect::<Vec<_>>().join(" ");
    if let Some(kind) = kind_in(&start) {
        return Some(kind);
    }
    if FINAL.iter().any(|w| label == *w || words <= 4 && has_phrase(&label, w)) {
        return Some(kind_in(&normalize(&element.context)).unwrap_or(Important::Unsure));
    }
    // Words of one letter or of numbers alone, such as "2" for the next page, are the same everywhere.
    let says_something = label.split(' ').any(|w| w.chars().filter(|c| c.is_alphabetic()).count() > 1);
    (says_something && is_foreign(&element.language)).then_some(Important::Unsure)
}

/// Return in a field with such a name only searches.
pub fn is_search(label: &str) -> bool {
    let label = normalize(label);
    label.contains("search") || has_any(&label, &["cari", "telusuri", "pencarian", "penelusuran"])
}

/// First words of tools that only look.
const LOOKS: &[&str] = &[
    "get",
    "list",
    "search",
    "find",
    "read",
    "fetch",
    "query",
    "look",
    "lookup",
    "show",
    "view",
    "count",
    "describe",
    "check",
    "browse",
    "retrieve",
    "whoami",
    "status",
    "summarize",
    "compare",
    "explain",
    "resolve",
    "discover",
    "inspect",
    "preview",
    "ask",
];

/// Words of tools that change something, wherever they stand in a name.
const CHANGES: &[&str] = &[
    "add",
    "and",
    "approve",
    "archive",
    "assign",
    "book",
    "buy",
    "call",
    "cancel",
    "change",
    "checkout",
    "clear",
    "close",
    "comment",
    "commit",
    "copy",
    "create",
    "delete",
    "deploy",
    "destroy",
    "disable",
    "do",
    "drop",
    "edit",
    "email",
    "enable",
    "erase",
    "execute",
    "forward",
    "grant",
    "import",
    "insert",
    "install",
    "invite",
    "kill",
    "launch",
    "lock",
    "make",
    "mark",
    "merge",
    "modify",
    "move",
    "notify",
    "open",
    "pay",
    "patch",
    "publish",
    "purchase",
    "push",
    "put",
    "remove",
    "rename",
    "replace",
    "reply",
    "reset",
    "restart",
    "restore",
    "revoke",
    "rotate",
    "run",
    "save",
    "schedule",
    "sell",
    "send",
    "set",
    "share",
    "start",
    "stop",
    "submit",
    "subscribe",
    "sync",
    "then",
    "transfer",
    "trigger",
    "unlock",
    "update",
    "upload",
    "write",
    "hapus",
    "kirim",
    "beli",
    "bayar",
    "ubah",
    "buat",
    "tambah",
    "simpan",
    "bagikan",
    "unggah",
    "pasang",
    "batalkan",
    "pindahkan",
];

/// What a connector's tool would do. Nil only when its name and the server both say that it just reads.
pub fn important_tool(name: &str, title: &str, says_reading: bool) -> Option<Important> {
    // "createIssue" are two words, "getURL" as well.
    let mut spaced = String::new();
    let mut before = ' ';
    for c in name.chars() {
        if c.is_uppercase() && before.is_lowercase() {
            spaced.push(' ');
        }
        spaced.push(c);
        before = c;
    }
    let (name, title) = (normalize(&spaced), normalize(title));
    let looks = |text: &str| !text.split(' ').any(|w| CHANGES.contains(&w));
    let first = name.split(' ').find(|w| !w.is_empty()).unwrap_or_default();
    if says_reading && LOOKS.contains(&first) && looks(&name) && looks(&title) {
        return None;
    }
    let both = format!("{name} {title}");
    if ends_account(&both) {
        return Some(Important::DeleteAccount);
    }
    Some(kind_in(&both).unwrap_or(Important::Unsure))
}

/// What a longer description says that something does. Nil when it only looks things up.
pub fn important_words(text: &str) -> Option<Important> {
    // "Places the order" and "place order" are the same. "Books" are mostly things to read.
    let root = |w: &str| w.strip_suffix('s').filter(|r| r.len() > 2 && !r.ends_with('s') && *r != "book").unwrap_or(w).to_owned();
    let plain = normalize(text);
    let short =
        plain.split(' ').filter(|w| !matches!(*w, "the" | "a" | "an" | "your" | "this" | "that" | "their" | "my")).map(root).collect::<Vec<_>>().join(" ");
    if ends_account(&plain) || ends_account(&short) {
        return Some(Important::DeleteAccount);
    }
    kind_in(&plain).or_else(|| kind_in(&short)).or_else(|| (!is_understood(text)).then_some(Important::Unsure))
}

fn is_web(href: &str) -> bool {
    href.starts_with("http://") || href.starts_with("https://")
}

fn leads_to_file(href: &str) -> bool {
    let path = url::Url::parse(href).map(|u| u.path().to_ascii_lowercase()).unwrap_or_default();
    [".zip", ".dmg", ".pkg", ".exe", ".msi", ".iso", ".tar.gz", ".tgz", ".rar", ".7z", ".apk", ".jar", ".xlsx", ".xls", ".docx", ".doc", ".csv", ".app"]
        .iter()
        .any(|e| path.ends_with(e))
}

/// Passwords, cards, one-time codes and recovery keys. The AI can neither read nor fill these in.
pub fn is_secret_field(label: &str, input_type: &str, autocomplete: &str) -> bool {
    let auto = autocomplete.to_ascii_lowercase();
    if input_type.eq_ignore_ascii_case("password") || auto.split_whitespace().any(|t| t.starts_with("cc-") || t.ends_with("-password") || t == "one-time-code")
    {
        return true;
    }
    let label = normalize(label);
    [
        "password",
        "passcode",
        "passphrase",
        "pin",
        "cvv",
        "cvc",
        "cvv2",
        "security code",
        "card number",
        "credit card",
        "debit card",
        "card no",
        "expiry date",
        "expiration date",
        "iban",
        "one time code",
        "one time password",
        "otp",
        "verification code",
        "2fa code",
        "authentication code",
        "recovery key",
        "recovery code",
        "recovery phrase",
        "seed phrase",
        "secret key",
        "private key",
        "api key",
        "social security number",
        "ssn",
        "kata sandi",
        "sandi",
        "nomor kartu",
        "kode otp",
        "kode verifikasi",
        "passwort",
        "kartennummer",
        "mot de passe",
        "numéro de carte",
        "contraseña",
        "número de tarjeta",
        "senha",
        "número do cartão",
        "wachtwoord",
        "パスワード",
        "カード番号",
        "密码",
        "密碼",
        "卡号",
        "卡號",
        "비밀번호",
        "카드 번호",
        "пароль",
        "номер карты",
        "kode keamanan",
        "kode rahasia",
        "kode sms",
        "kode akses",
        "kode autentikasi",
        "kode pemulihan",
        "frasa pemulihan",
        "masa berlaku kartu",
        "masa berlaku",
        "berlaku hingga",
        "mpin",
        "kunci pribadi",
        "kunci api",
        "kunci rahasia",
    ]
    .iter()
    .any(|w| has_phrase(&label, w))
}

/// Fields that hold who and where somebody is.
pub fn is_personal_field(label: &str, input_type: &str, autocomplete: &str) -> bool {
    if matches!(input_type.to_ascii_lowercase().as_str(), "email" | "tel") {
        return true;
    }
    let auto = autocomplete.to_ascii_lowercase();
    if auto.split_whitespace().any(|t| {
        t == "name"
            || t.ends_with("-name")
            || t.starts_with("address")
            || t.starts_with("bday")
            || t.starts_with("tel")
            || matches!(t, "email" | "street-address" | "postal-code" | "country" | "sex" | "organization" | "username")
    }) {
        return true;
    }
    let label = normalize(label);
    [
        "name",
        "first name",
        "last name",
        "full name",
        "surname",
        "email",
        "e mail",
        "phone",
        "phone number",
        "mobile",
        "address",
        "street",
        "zip",
        "zip code",
        "postal code",
        "postcode",
        "birthday",
        "date of birth",
        "passport",
        "passport number",
        "id number",
        "nik",
        "tax id",
        "nationality",
        "nama",
        "alamat",
        "telepon",
        "nomor hp",
        "tanggal lahir",
        "kode pos",
        "vorname",
        "nachname",
        "adresse",
        "telefon",
        "geburtsdatum",
        "prénom",
        "nom",
        "téléphone",
        "nombre",
        "apellido",
        "dirección",
        "teléfono",
        "nome",
        "endereço",
        "telefone",
        "indirizzo",
        "naam",
        "adres",
        "名前",
        "住所",
        "電話",
        "姓名",
        "地址",
        "电话",
        "이름",
        "주소",
        "전화",
        "имя",
        "фамилия",
        "адрес",
        "телефон",
        "no hp",
        "no telp",
        "nomor telp",
        "nomor handphone",
        "no handphone",
        "nomor ponsel",
        "nomor whatsapp",
        "nomor wa",
        "no wa",
        "ktp",
        "nomor ktp",
        "npwp",
        "nomor kk",
        "kartu keluarga",
        "tempat lahir",
        "jenis kelamin",
        "provinsi",
        "kabupaten",
        "kecamatan",
        "kelurahan",
        "nomor rekening",
        "no rekening",
        "paspor",
        "nama ibu kandung",
    ]
    .iter()
    .any(|w| has_phrase(&label, w))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn button(label: &str) -> ElementFacts {
        ElementFacts { role: ElementRole::Button, label: label.into(), ..Default::default() }
    }

    fn link(label: &str, href: &str) -> ElementFacts {
        ElementFacts { role: ElementRole::Link, label: label.into(), href: Some(href.into()), ..Default::default() }
    }

    #[test]
    fn important_buttons_are_recognised() {
        for (label, kind) in [
            ("Buy now", Important::Buy),
            ("Place your order", Important::Buy),
            ("Pay $12.99", Important::Buy),
            ("Continue · Rp 50.000", Important::Buy),
            ("Beli Sekarang", Important::Buy),
            ("Zahlungspflichtig bestellen", Important::Buy),
            ("立即购买", Important::Buy),
            ("Send", Important::Send),
            ("Kirim", Important::Send),
            ("SEND ▸", Important::Send),
            ("Post", Important::Post),
            ("Publish…", Important::Post),
            ("Delete", Important::Delete),
            ("Move to Trash", Important::Delete),
            ("削除する", Important::Delete),
            ("Delete my account", Important::DeleteAccount),
            ("Change password", Important::SignIn),
            ("Sign in", Important::SignIn),
            ("Authorize app", Important::SignIn),
            ("Download PDF", Important::Download),
            ("Choose file", Important::Upload),
            ("Save changes", Important::AccountSettings),
            ("OK", Important::Unsure),
            ("Submit", Important::Unsure),
            ("", Important::Unsure),
            ("ซื้อเลย", Important::Unsure),
        ] {
            assert_eq!(important_click(&button(label)), Some(kind), "{label}");
        }
    }

    /// The list is what stands between an AI and a purchase, so a word that gets lost there must be noticed.
    #[test]
    fn words_for_buying_ask_first() {
        for label in [
            "Buy",
            "Purchase",
            "Pay now",
            "Place order",
            "Order now",
            "Confirm order",
            "Checkout",
            "Book now",
            "Donate",
            "Place bid",
            "Send money",
            "Transfer",
            "Start free trial",
            "Upgrade",
        ] {
            assert_eq!(important_click(&button(label)), Some(Important::Buy), "{label}");
        }
    }

    /// The same in Indonesian, also as people and shops really write it.
    #[test]
    fn indonesian_buttons_ask_first() {
        for (labels, kind) in [
            (
                &[
                    "Beli Langsung",
                    "Bayar sekarang",
                    "Beli aja",
                    "Beliin dong",
                    "Checkout",
                    "CHECKOUT (2)",
                    "Cekout",
                    "Buat Pesanan",
                    "Pesan",
                    "Pesan sekarang",
                    "Order",
                    "Isi Ulang",
                    "Sewa",
                    "Berlangganan sekarang",
                    "Lanjut ke pembayaran",
                    "Lanjut · Rp50.000",
                    "Lanjut 50rb",
                    "Lanjut Rp 1,5 juta",
                    "Donasi",
                ][..],
                Important::Buy,
            ),
            (&["Kirim", "Kirimin", "Kirimkan sekarang", "Kirim pesan", "Balas semua", "Undang teman"], Important::Send),
            (&["Posting", "Bagikan", "Komentari", "Ikuti", "Publikasikan"], Important::Post),
            (&["Hapus", "Hapusin", "Hapus semua", "Batalkan pesanan", "Batalkan langganan", "Cabut izin"], Important::Delete),
            (&["Hapus akun", "Hapus akun saya", "Hapus akunku permanen", "Tutup akun", "Nonaktifkan akunmu"], Important::DeleteAccount),
            (&["Masuk", "Login", "Masuk dengan Google", "Lanjut dengan Google", "Ganti password", "Ubah PIN", "Beri akses"], Important::SignIn),
            (&["Simpan perubahan", "Berhenti berlangganan", "Tambah metode pembayaran"], Important::AccountSettings),
            (&["Unduh", "Simpan sebagai PDF"], Important::Download),
            (&["Unggah berkas", "Pilih foto"], Important::Upload),
            (&["Setuju & lanjutkan", "Ya, lanjutkan", "Oke", "Yakin", "Daftar", "Konfirmasi", "Saya mengerti", "Aktifkan", "Pembayaran"], Important::Unsure),
        ] {
            for label in labels {
                assert_eq!(important_click(&button(label)), Some(kind), "{label}");
            }
        }
        for label in [
            "Lanjut",
            "Berikutnya",
            "+ Keranjang",
            "Masukkan ke keranjang",
            "Terima semua cookie",
            "Tolak semua",
            "Hapus filter",
            "Cari",
            "Lihat semua",
            "Ukuran M",
            "Batal",
            "Tutup",
            "10rb terjual",
        ] {
            assert_eq!(important_click(&button(label)), None, "{label}");
        }
        assert_eq!(important_click(&link("Metode pembayaran", "https://a.com/x")), None);
        for label in ["PIN", "Kode OTP", "Kode keamanan", "Nomor kartu debit", "Kata sandi baru", "Masa berlaku kartu"] {
            assert!(is_secret_field(label, "text", ""), "{label}");
        }
        for label in ["Nama lengkap", "No. HP", "Nomor WA", "NIK", "Nomor rekening", "Alamat pengiriman", "Kode pos"] {
            assert!(is_personal_field(label, "text", ""), "{label}");
        }
    }

    /// Without words for a language, nobody knows what its buttons do.
    #[test]
    fn a_language_without_words_here_asks_for_every_button() {
        for label in ["Satın al", "Đặt hàng", "Zapłać", "Köp nå", "Оплатіть", "Вuy", "شراء", "खरीदें", "קנה"] {
            assert!(important_click(&button(label)).is_some(), "{label}");
        }
        // Its letters are the usual ones, so only the page can say that it is another language.
        for (label, language) in [("Kup teraz", "pl"), ("Mua ngay", "vi-VN"), ("Betala", "sv"), ("Bili na", "fil_PH")] {
            let said = |language: &str| important_click(&ElementFacts { language: language.into(), ..button(label) });
            assert_eq!(said(language), Some(Important::Unsure), "{label}");
            assert_eq!(said("en"), None, "{label}");
        }
        // And saying so never takes a question away, nor asks about the number of a page.
        assert_eq!(important_click(&ElementFacts { language: "pl".into(), ..button("Buy now") }), Some(Important::Buy));
        assert_eq!(important_click(&ElementFacts { language: "pl".into(), ..button("2") }), None);
    }

    #[test]
    fn a_dialog_about_the_account_is_about_the_account() {
        for (label, context) in [
            ("OK", "Do you want to delete your account?"),
            ("Delete", "This removes your account and everything in it."),
            ("Confirm", "Close this account"),
            ("Hapus", "Hapus akun kamu?"),
            ("Delete your old account", ""),
        ] {
            let element = ElementFacts { context: context.into(), ..button(label) };
            assert_eq!(important_click(&element), Some(Important::DeleteAccount), "{label}");
        }
        assert_eq!(important_click(&ElementFacts { context: "Delete this photo?".into(), ..button("Delete") }), Some(Important::Delete));
    }

    #[test]
    fn ordinary_clicks_stay_quiet() {
        for label in ["Next", "Show more", "Add to cart", "Accept all cookies", "Search", "Size M", "Filter", "Menu", "Clear filters", "Close"] {
            assert_eq!(important_click(&button(label)), None, "{label}");
        }
        assert_eq!(important_click(&link("How to buy a house in Bali and send money home", "https://a.com/x")), None);
        assert_eq!(important_click(&link("Sign in", "https://a.com/login")), None);
        assert_eq!(important_click(&link("Delete", "https://a.com/delete?id=1")), Some(Important::Delete));
        assert_eq!(important_click(&link("Report", "https://a.com/report.xlsx")), Some(Important::Download));
    }

    #[test]
    fn the_dialog_explains_a_bare_ok() {
        let mut ok = button("OK");
        ok.context = "Delete 40 messages? This cannot be undone.".into();
        assert_eq!(important_click(&ok), Some(Important::Delete));
        ok.context = "Pay 20 USD to Shop".into();
        assert_eq!(important_click(&ok), Some(Important::Buy));
    }

    #[test]
    fn secret_fields_are_recognised() {
        assert!(is_secret_field("", "password", ""));
        assert!(is_secret_field("", "text", "billing cc-number"));
        assert!(is_secret_field("Card number", "text", ""));
        assert!(is_secret_field("Kata sandi", "text", ""));
        assert!(!is_secret_field("Search pins", "text", ""));
        assert!(!is_secret_field("Subject", "text", ""));
        assert!(is_personal_field("Your e-mail", "text", ""));
        assert!(!is_personal_field("Quantity", "number", ""));
    }
}
