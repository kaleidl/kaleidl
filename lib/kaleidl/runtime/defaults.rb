# frozen_string_literal: true

module Kaleidl
  module Runtime
    # The English label vocabulary backing `{key}` tokens in label
    # template patterns — loaded from the shared builtins.json
    # definitions (the isodoc i18n key set); hosts supply language
    # tables through Kaleidl::Runtime::Engine labels:.
    module Defaults
      LABEL_VOCABULARY = Kaleidl::Builtins.label_vocabulary.freeze
    end
  end
end
