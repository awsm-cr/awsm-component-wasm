require "awsm-component-ast"
require "awsm-wasm"
require "awsm-wat"

# Binary format of components.
#
# ```
# component = Awsm::Component::Binary::Parser.parse(bytes)
# bytes = Awsm::Component::Binary::Encoder.encode(component)
# ```
module Awsm::Component::Binary
  # The component preamble: magic, version and layer.
  PREAMBLE = Bytes[0x00, 0x61, 0x73, 0x6d, 0x0d, 0x00, 0x01, 0x00]

  # Whether the bytes start like a component rather than a core module.
  def self.component?(bytes : Bytes) : Bool
    bytes.size >= 8 && bytes[0, 4] == PREAMBLE[0, 4] && bytes[6, 2] == PREAMBLE[6, 2]
  end

  # :nodoc:
  enum SectionId : UInt8
    Custom       =  0
    CoreModule   =  1
    CoreInstance =  2
    CoreType     =  3
    Component    =  4
    Instance     =  5
    Alias        =  6
    Type         =  7
    Canon        =  8
    Start        =  9
    Import       = 10
    Export       = 11
    Value        = 12
  end
end

require "./awsm/component/binary/*"

# Text format of components.
#
# ```
# component = Awsm::Component::Text::Parser.parse("(component)")
# text = Awsm::Component::Text::Printer.print(component)
# ```
module Awsm::Component::Text
end

require "./awsm/component/text/index_space"
require "./awsm/component/text/*"

# WebAssembly in pure Crystal, made of the shards at https://github.com/awsm-cr.
module Awsm
  # The WebAssembly Component Model.
  module Component
  end
end
