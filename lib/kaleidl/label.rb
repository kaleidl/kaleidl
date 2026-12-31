# frozen_string_literal: true

module Kaleidl
  # MN 112 "Label" — a machine-readable label assigned to a content
  # element, carrying the rendered local and global label strings plus
  # the intermediate values used to build them.
  class Label < Lutaml::Model::Serializable
    attribute :value, :string
    attribute :global_value, :string
    attribute :hierarchical, :string
    attribute :sequence_value, :string
    attribute :position, :integer
    attribute :labeller_id, :string
    attribute :content_element, :string
    # The document-unique anchor the element was assigned
    # (kaleidl/kaleidl-rs#136); nil when the labeller declares no anchor
    # or it renders empty.
    attribute :anchor, :string

    hsh do
      map "value", to: :value
      map "global_value", to: :global_value
      map "hierarchical", to: :hierarchical
      map "sequence_value", to: :sequence_value
      map "position", to: :position
      map "labeller_id", to: :labeller_id
      map "content_element", to: :content_element
      map "anchor", to: :anchor, render_nil: :as_nil
    end

    json do
      map "value", to: :value
      map "global_value", to: :global_value
      map "hierarchical", to: :hierarchical
      map "sequence_value", to: :sequence_value
      map "position", to: :position
      map "labeller_id", to: :labeller_id
      map "content_element", to: :content_element
      map "anchor", to: :anchor, render_nil: :as_nil
    end

    # The runtime element this label is attached to. Not serialized: the
    # element belongs to the host content tree, not to the profile.
    attr_accessor :element

    # The native runtime's and the ports' name for +global_value+.
    def reference
      global_value
    end

    # The explainable-labels record of this label (kaleidl/kaleidl-rs#85):
    # +assignment+ (the value), +reference+, +hierarchical+,
    # +sequence_value+, +position+, +labeller_id+ and +anchor+ — the
    # optional members are null when absent, as the core's manifest
    # record carries them.
    def manifest
      {
        "assignment" => value,
        "reference" => reference,
        "hierarchical" => hierarchical,
        "sequence_value" => sequence_value,
        "position" => position,
        "labeller_id" => labeller_id,
        "anchor" => anchor,
      }
    end
  end
end
