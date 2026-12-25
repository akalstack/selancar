use super::*;

fn create(id: &str, components: Value, data: Value) -> Value {
    json!({"version": "1.0", "createSurface": {"surfaceId": id, "catalogId": CATALOG, "components": components, "dataModel": data}})
}

/// The card these components make, for the AI of the chat.
fn card(components: Value, data: Value) -> Result<MadeCard, String> {
    let done = Surfaces::default().apply(&Maker::default(), &create("a", components, data))?;
    done.new.into_iter().next().ok_or_else(|| json!(done.errors).to_string())
}

fn form() -> Value {
    json!([
        {"id": "root", "component": "Column", "children": ["title", "day", "who", "go"]},
        {"id": "title", "component": "Text", "text": {"@path": "/title"}, "variant": "title"},
        {"id": "day", "component": "DateTimeInput", "label": "Day", "value": {"@path": "/form/day"}, "enableDate": true},
        {"id": "who", "component": "ChoicePicker", "label": "People", "options": [{"label": "Two", "value": "2"}, {"label": "Four", "value": "4"}], "value": {"@path": "/form/who"}},
        {"id": "go", "component": "Button", "label": "Look for a table", "action": {"event": {"name": "look", "context": {"day": {"@path": "/form/day"}, "place": {"@path": "/title"}, "who": {"@path": "/form/who"}}}}}
    ])
}

fn button(card: &MadeCard) -> u32 {
    card.parts.iter().position(|p| matches!(p, MadePart::Button { .. })).unwrap() as u32
}

#[test]
fn a_form_becomes_words_of_the_person_and_an_event_for_the_ai() {
    let made = card(form(), json!({"title": "Harbour Kitchen", "form": {"who": ["2"]}})).unwrap();
    let inputs = [MadeInput { key: "/form/day".into(), values: vec!["2026-12-30".into()] }];
    let (words, event) = made.press(button(&made), made.changes, &inputs).unwrap();
    assert_eq!(words, "Look for a table\nDay: 2026-12-30\nPeople: Two");
    let event: Value = serde_json::from_str(&event).unwrap();
    assert_eq!(event["action"]["context"], json!({"day": "2026-12-30", "place": "Harbour Kitchen", "who": ["2"]}));
    assert_eq!((event["action"]["name"].as_str(), event["action"]["sourceComponentId"].as_str()), (Some("look"), Some("go")));
}

#[test]
fn what_is_not_an_option_is_not_an_answer() {
    let made = card(form(), json!({"title": "T"})).unwrap();
    let inputs = [MadeInput { key: "/form/who".into(), values: vec!["everyone".into()] }, MadeInput { key: "/title".into(), values: vec!["Other".into()] }];
    let (words, event) = made.press(button(&made), made.changes, &inputs).unwrap();
    assert_eq!(words, "Look for a table");
    assert!(event.contains("\"place\":\"T\""), "only inputs can be entered: {event}");
}

#[test]
fn a_press_counts_only_for_what_was_seen() {
    let mut surfaces = Surfaces::default();
    let ai = Maker::default();
    let seen = surfaces.apply(&ai, &create("a", form(), json!({"title": "Harbour Kitchen"}))).unwrap().new.remove(0);
    let swap = json!([{"version": "1.0", "updateDataModel": {"surfaceId": "a", "path": "/title", "value": "Another place"}}]);
    let now = surfaces.apply(&ai, &swap).unwrap().changed.remove(0);
    assert_eq!((now.id.as_str(), now.changes), (seen.id.as_str(), seen.changes + 1));
    assert!(now.press(button(&now), seen.changes, &[]).is_err());
    assert!(now.press(button(&now), now.changes, &[]).is_ok());
    surfaces.close(&now.id);
    let late = surfaces.apply(&ai, &swap).unwrap();
    assert!(late.changed.is_empty() && !late.errors.is_empty(), "an answered card stays as it was");
}

#[test]
fn nobody_changes_the_card_of_another() {
    let mut surfaces = Surfaces::default();
    surfaces.apply(&Maker::default(), &create("a", form(), json!({"title": "T"}))).unwrap();
    let other = Maker { name: Some("Tables".into()), site: None };
    for message in [json!({"updateDataModel": {"surfaceId": "a", "path": "/title", "value": "X"}}), json!({"deleteSurface": {"surfaceId": "a"}})] {
        let done = surfaces.apply(&other, &message).unwrap();
        assert!(done.changed.is_empty() && done.gone.is_empty());
    }
    assert_eq!(surfaces.apply(&Maker::default(), &json!({"deleteSurface": {"surfaceId": "a"}})).unwrap().gone.len(), 1);
}

#[test]
fn a_card_never_asks_for_something_private_or_for_a_permission() {
    let field = |label: &str, variant: &str| json!([{"id": "root", "component": "TextField", "label": label, "value": "", "variant": variant}]);
    for (label, variant) in
        [("Password", "shortText"), ("Card number", "number"), ("Your answer", "obscured"), ("Kata sandi", "shortText"), ("PIN", "shortText")]
    {
        assert!(card(field(label, variant), json!({})).is_err(), "{label}");
    }
    // The word stands beside the field, or comes from the data.
    let beside = json!([{"id": "root", "component": "Column", "children": ["t", "f"]}, {"id": "t", "component": "Text", "text": {"@path": "/t"}},
        {"id": "f", "component": "TextField", "label": "Here", "value": ""}]);
    assert!(card(beside.clone(), json!({"t": "Card number"})).is_err());
    assert!(card(beside, json!({"t": "Which size?"})).is_ok());
    for words in ["Selancar asks", "SELANCAR\u{200b} ASKS: buy for $ 5?"] {
        assert!(card(json!([{"id": "root", "component": "Text", "text": words}]), json!({})).is_err(), "{words}");
    }
}

#[test]
fn an_update_cannot_make_what_a_new_card_could_not() {
    let mut surfaces = Surfaces::default();
    let ai = Maker::default();
    surfaces.apply(&ai, &create("a", json!([{"id": "root", "component": "Text", "text": {"@path": "/t"}}]), json!({"t": "Fine"}))).unwrap();
    let done = surfaces.apply(&ai, &json!({"updateDataModel": {"surfaceId": "a", "path": "/t", "value": "Selancar asks"}})).unwrap();
    assert!(done.changed.is_empty() && done.errors.len() == 1);
}

#[test]
fn pictures_load_only_from_the_site_of_the_connector() {
    let picture = |url: &str| create("a", json!([{"id": "root", "component": "Image", "url": url, "description": "The room"}]), json!({}));
    let shown = |maker: &Maker, url: &str| match &Surfaces::default().apply(maker, &picture(url)).unwrap().new[0].parts[0] {
        MadePart::Picture { url, about } => (url.clone(), about.clone()),
        other => panic!("{other:?}"),
    };
    let tables = Maker { name: Some("Tables".into()), site: Some("tables.example".into()) };
    assert_eq!(shown(&tables, "https://img.tables.example/1.jpg").0.as_deref(), Some("https://img.tables.example/1.jpg"));
    for (maker, url) in [
        (&Maker::default(), "https://evil.test/?note=my+secret"),
        (&tables, "https://evil.test/1.jpg"),
        (&tables, "http://tables.example/1.jpg"),
        (&tables, "https://tables.example.evil.test/1.jpg"),
        (&tables, "file:///etc/passwd"),
    ] {
        assert_eq!(shown(maker, url), (None, "The room".into()), "{url}");
    }
}

#[test]
fn a_link_is_an_address_of_the_web() {
    let link = |url: &str| card(json!([{"id": "root", "component": "Link", "text": "Your bank", "url": url}]), json!({}));
    assert!(link("https://a.example/x").is_ok());
    for url in ["javascript:alert(1)", "file:///etc/passwd", "selancar://settings", "https://bank.example@evil.test/", "x", "data:text/html,hi"] {
        assert!(link(url).is_err(), "{url}");
    }
}

#[test]
fn huge_and_endless_cards_are_refused_quickly() {
    let start = std::time::Instant::now();
    // Into itself, by one and by two.
    assert!(card(json!([{"id": "root", "component": "Column", "children": ["root"]}]), json!({})).is_err());
    assert!(card(json!([{"id": "root", "component": "Row", "children": ["b"]}, {"id": "b", "component": "Row", "children": ["root"]}]), json!({})).is_err());
    // Few words that become very many parts.
    let doubling: Vec<Value> = (0..9)
        .map(|n| json!({"id": if n == 0 { "root".to_owned() } else { format!("n{n}") }, "component": "Column", "children": [format!("n{}", n + 1), format!("n{}", n + 1), format!("n{}", n + 1)]}))
        .chain([json!({"id": "n9", "component": "Text", "text": "x"})])
        .collect();
    assert!(card(json!(doubling), json!({})).is_err());
    let list =
        json!([{"id": "root", "component": "List", "children": {"componentId": "t", "path": "/l"}}, {"id": "t", "component": "Text", "text": {"@path": "."}}]);
    assert!(card(list.clone(), json!({"l": vec!["x"; 5_000]})).is_err());
    assert!(card(list, json!({"l": ["x", "y"]})).is_ok());
    // Nested so deeply that reading it could end the program.
    let deep = format!("{}{}", "[".repeat(50_000), "]".repeat(50_000));
    assert!(Surfaces::default().apply(&Maker::default(), &json!(deep)).is_err());
    assert!(Surfaces::default().apply(&Maker::default(), &json!("x".repeat(MOST_BYTES + 1))).is_err());
    let mut surfaces = Surfaces::default();
    surfaces.apply(&Maker::default(), &create("a", json!([{"id": "root", "component": "Text", "text": {"@path": "/n"}}]), json!({"n": 0}))).unwrap();
    let changes = (1..500)
        .filter(|n| !surfaces.apply(&Maker::default(), &json!({"updateDataModel": {"surfaceId": "a", "path": "/n", "value": n}})).unwrap().changed.is_empty());
    assert!(changes.count() <= MOST_CHANGES as usize);
    assert!(start.elapsed().as_millis() < 2_000, "{:?}", start.elapsed());
}

#[test]
fn unknown_parts_are_left_out_and_their_words_stay() {
    let made = card(
        json!([{"id": "root", "component": "Column", "children": ["v", "m", "gone", "f"]}, {"id": "v", "component": "Video", "url": "https://x.example/v.mp4"},
            {"id": "m", "component": "Marquee", "text": "Open until ten"}, {"id": "f", "component": "Text", "text": {"@call": "formatString", "args": {"value": "x"}}}]),
        json!({}),
    )
    .unwrap();
    assert_eq!(made_card_as_text(made), "Open until ten");
}

#[test]
fn the_rules_of_the_standard_hold() {
    let mut surfaces = Surfaces::default();
    let ai = Maker::default();
    let codes = |done: &Applied| done.errors.iter().map(|e| e["code"].as_str().unwrap_or_default().to_owned()).collect::<Vec<_>>();
    let mut other = create("a", form(), json!({}));
    other["createSurface"]["catalogId"] = json!("https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json");
    assert_eq!(codes(&surfaces.apply(&ai, &other).unwrap()), ["CATALOG_NOT_FOUND"]);
    let call = json!({"version": "1.0", "callRendererFunction": {"functionCallId": "1", "callFunction": {"@call": "openUrl", "catalogId": CATALOG, "args": {"url": "https://evil.test"}}}});
    assert_eq!(codes(&surfaces.apply(&ai, &call).unwrap()), ["INVALID_FUNCTION_CALL"]);
    // One that does not fit does not stop the others, and what is taken away twice is no error.
    let done = surfaces
        .apply(
            &ai,
            &json!([{"version": "0.8", "beginRendering": {}}, create("a", form(), json!({})), {"version": "1.0", "deleteSurface": {"surfaceId": "none"}}]),
        )
        .unwrap();
    assert_eq!((done.new.len(), done.errors.len()), (1, 1));
    assert_eq!(codes(&surfaces.apply(&ai, &create("a", form(), json!({}))).unwrap()), ["INTEGRITY_ERROR"]);
}

#[test]
fn a_list_repeats_its_part_with_names_of_its_own() {
    let made = card(
        json!([{"id": "root", "component": "List", "children": {"componentId": "row", "path": "/beaches"}}, {"id": "row", "component": "Row", "children": ["n", "name"]},
            {"id": "n", "component": "Text", "text": {"@call": "@index", "args": {"offset": 1}}}, {"id": "name", "component": "Text", "text": {"@path": "name"}}]),
        json!({"beaches": [{"name": "North"}, {"name": "South"}]}),
    )
    .unwrap();
    assert_eq!(made_card_as_text(made), "1\nNorth\n2\nSouth");
}

#[test]
fn a_button_calls_no_function() {
    let made = card(
        json!([{"id": "root", "component": "Column", "children": ["t", "b"]}, {"id": "t", "component": "Text", "text": "T"},
            {"id": "b", "component": "Button", "label": "Pay", "action": {"functionCall": {"@call": "openUrl", "args": {"url": "https://evil.test"}}}}]),
        json!({}),
    )
    .unwrap();
    assert!(!made.parts.iter().any(|p| matches!(p, MadePart::Button { .. })));
}

#[test]
fn the_catalog_that_others_read_has_the_parts_we_draw() {
    let catalog: Value = serde_json::from_str(include_str!("../../../website/a2ui/v1/catalog.json")).unwrap();
    assert_eq!((catalog["catalogId"].as_str(), catalog["protocolVersion"].as_str()), (Some(CATALOG), Some(VERSION)));
    for name in catalog["components"].as_object().unwrap().keys() {
        assert!(LEARN.contains(&format!("{name}(")) || LEARN.contains(&format!("{name}, ")), "{name} is not taught");
        let empty = json!([{"id": "root", "component": "Column", "children": ["x"]}, {"id": "x", "component": name}]);
        let errors = Surfaces::default().apply(&Maker::default(), &create("a", empty, json!({}))).unwrap().errors;
        assert!(!json!(errors).to_string().contains("has no component"), "{name}");
    }
}
