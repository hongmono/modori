//! Wire types for v1. Keep extension fields across app cache and hub round trips.
pub mod rive;

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

pub const API_PREFIX: &str = "/v1";
pub const APP_HEADER: &str = "X-Modori-App";
pub const LOGIN_HEADER: &str = "Tailscale-User-Login";

macro_rules! wire {
    ($name:ident { $($field:ident : $ty:ty),* $(,)? }) => {
        #[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
        #[serde(rename_all="camelCase")]
        pub struct $name {
            $(pub $field: $ty,)*
            #[serde(flatten)]
            pub extra: Map<String,Value>,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HubEvent {
    pub id: i64,
    pub at: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub subject: String,
    pub data: Value,
}
wire!(Events { events: Vec<HubEvent> });
wire!(Attachment {
    id: String,
    filename: String,
    content_type: String,
    size: u64
});
wire!(Message { id:String, channel_id:String, author:String, text:String,
    timestamp:String, attachments:Vec<Attachment>, reactions:Vec<String> });
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SequencedMessage {
    pub seq: i64,
    #[serde(flatten)]
    pub message: Message,
}
wire!(MessagePage { messages:Vec<SequencedMessage>, more:Option<i64> });
wire!(Room { id:String, title:String, forum:Option<String>, tags:Vec<String>,
    typing:bool, typing_until:i64, activity:i64, version:Option<String>,
    status:Option<String>, read_seq:i64, unread_count:i64, last_reply:i64 });
wire!(Channel {
    id: String,
    title: String,
    kind: String
});
wire!(Directory { rooms:Vec<Room>, channels:Vec<Channel> });
wire!(Delivery {
    seq: i64,
    channel_id: String
});
wire!(DeliveryBatch { cursor:i64, events:Vec<Delivery> });
wire!(Space {
    id: String,
    title: String,
    revision: i64,
    room_id: String,
    content_version: i64,
    attached: bool,
    visible: bool,
    placement: String
});
wire!(Spaces { spaces:Vec<Space> });
wire!(Task { id:String, title:String, state:String, needs_input:bool, link:Option<String>,
    last_activity_at:Option<String>, check:Value });
wire!(AssistantRequest { id:String, at:String, source:String, title:String, text:String,
    thread:Option<String>, state:String, answer:Option<String>, answered_at:Option<String> });
wire!(Usage { at:Option<String>, stale:bool, five:Value, week:Value });
wire!(Dashboard { generated_at:String, needs_input:Vec<Task>, active:Vec<Task>,
    counts:Value, usage:Usage, services:Vec<Value> });
wire!(AppRelease {
    version_name: String,
    version_code: i64,
    commit: String,
    sha256: String,
    size: u64,
    built_at: String
});

/// The active assistant. Clients must tolerate older hubs with no profile.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct AssistantProfile {
    pub assistant_id: String,
    pub name: String,
    pub avatar: Option<String>,
    pub tone: String,
    pub address: String,
    pub color: Option<String>,
    pub receipt_icon: String,
}
impl Default for AssistantProfile {
    fn default() -> Self {
        Self {
            assistant_id: "default".into(),
            name: "Assistant".into(),
            avatar: None,
            tone: String::new(),
            address: String::new(),
            color: None,
            receipt_icon: "paw".into(),
        }
    }
}
/// A drawer target keeps the original room or space ID. The extension ID is
/// used for preferences and may differ (for example a managed space).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Surface {
    pub kind: String,
    pub id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Extension {
    pub id: String,
    // Missing on legacy hubs. An explicit [] is a feature without a drawer entry.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub surfaces: Option<Vec<Surface>>,
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(untagged, deny_unknown_fields)]
pub enum ExtensionChange {
    Toggle {
        id: String,
        enabled: bool,
    },
    /// Off the list but kept, with everything written there. False puts it back.
    Delete {
        id: String,
        deleted: bool,
    },
    Reorder {
        order: Vec<String>,
    },
}

wire!(ScreenComponent {
    id: String,
    component: String
});
wire!(ScreenPage { id:String, title:String, root:String, components:Vec<ScreenComponent>, data:Map<String,Value>, next:Option<String> });
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ScreenAction {
    pub action: String,
    pub values: Map<String, Value>,
}
wire!(Capabilities { assistant_id:String, profile:AssistantProfile, extensions:Vec<Extension> });

/// Source compatibility for clients built against the first v1 Rust bindings.
pub type ModoriRequest = AssistantRequest;
