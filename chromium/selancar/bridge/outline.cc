// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/outline.h"

#include <string>
#include <utility>

#include "base/functional/bind.h"
#include "base/json/json_writer.h"
#include "base/values.h"
#include "components/optimization_guide/content/browser/page_content_proto_provider.h"
#include "components/optimization_guide/proto/features/common_quality_data.pb.h"
#include "content/public/browser/web_contents.h"
#include "third_party/blink/public/mojom/content_extraction/ai_page_content.mojom.h"

namespace selancar {
namespace {

namespace proto = optimization_guide::proto;

// A page can nest as deep as it likes, and this runs in the process of the whole browser.
constexpr int kDeepest = 200;

base::DictValue Entry(const proto::ContentNode& node, int depth) {
  const proto::ContentAttributes& facts = node.content_attributes();
  base::DictValue entry;
  entry.Set("kind", static_cast<int>(facts.attribute_type()));
  if (facts.has_common_ancestor_dom_node_id()) {
    entry.Set("id", facts.common_ancestor_dom_node_id());
  }
  if (!facts.label().empty()) {
    entry.Set("label", facts.label());
  }
  if (facts.has_aria_role()) {
    entry.Set("role", static_cast<int>(facts.aria_role()));
  }
  if (facts.interaction_info().is_clickable()) {
    entry.Set("isClickable", true);
  }
  if (facts.interaction_info().is_editable()) {
    entry.Set("isEditable", true);
  }
  if (facts.has_text_data()) {
    entry.Set("text", facts.text_data().text_content());
  } else if (facts.has_image_data()) {
    entry.Set("text", facts.image_data().image_caption());
  } else if (facts.has_svg_root_data()) {
    entry.Set("text", facts.svg_root_data().inner_text());
  } else if (facts.has_anchor_data()) {
    entry.Set("link", facts.anchor_data().url());
  } else if (facts.has_iframe_data()) {
    entry.Set("frame", facts.iframe_data().frame_data().url());
  } else if (facts.has_form_control_data()) {
    const proto::FormControlData& field = facts.form_control_data();
    entry.Set("name", field.field_name());
    entry.Set("value", field.field_value());
    entry.Set("placeholder", field.placeholder());
    entry.Set("isChecked", field.is_checked());
    entry.Set("isRequired", field.is_required());
    base::ListValue options;
    for (const proto::SelectOption& option : field.select_options()) {
      options.Append(option.text());
    }
    if (!options.empty()) {
      entry.Set("options", std::move(options));
    }
  }
  const proto::BoundingRect& box = facts.geometry().outer_bounding_box();
  if (box.width() && box.height()) {
    entry.Set("box", base::ListValue().Append(box.x()).Append(box.y()).Append(box.width()).Append(box.height()));
  }
  if (depth < kDeepest && !node.children_nodes().empty()) {
    base::ListValue inside;
    for (const proto::ContentNode& child : node.children_nodes()) {
      inside.Append(Entry(child, depth + 1));
    }
    entry.Set("inside", std::move(inside));
  }
  return entry;
}

}  // namespace

void ReadOutline(content::WebContents* contents, SelancarTextDone done, void* context) {
  optimization_guide::GetAIPageContent(
      contents, optimization_guide::ActionableAIPageContentOptions(/*on_critical_path=*/true),
      base::BindOnce(
          [](SelancarTextDone done, void* context, optimization_guide::AIPageContentResultOrError result) {
            if (!result.has_value()) {
              done(context, false, result.error().message.c_str());
              return;
            }
            done(context, true, base::WriteJson(Entry(result->proto.root_node(), 0)).value_or("{}").c_str());
          },
          done, context));
}

}  // namespace selancar
