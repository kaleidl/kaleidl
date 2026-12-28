# frozen_string_literal: true

module Kaleidl
  # Parsing of LADL profile instances written in the LutaML instance
  # syntax used by MN 112 (`.lml` documents).
  module Lml
    autoload :Parser, "kaleidl/lml/parser"
    autoload :Document, "kaleidl/lml/document"
    autoload :Instance, "kaleidl/lml/instance"
    autoload :Loader, "kaleidl/lml/loader"
    autoload :Writer, "kaleidl/lml/writer"
  end
end
