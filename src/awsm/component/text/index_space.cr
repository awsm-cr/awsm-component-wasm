module Awsm::Component::Text
  # :nodoc:
  alias AnySort = AST::Sort | AST::CoreSort

  # The definitions of one sort in a scope, and the names of those that have one.
  #
  # :nodoc:
  class IndexSpace
    getter size = 0_u32
    getter names = {} of String => UInt32

    # Adds a definition and returns its index, or nil when the name is taken.
    def add(name : String?) : UInt32?
      return nil if name && @names.put_if_absent(name, @size) != @size
      @size.tap { @size += 1 }
    end
  end

  # Lets the parser of core types find the types of a scope.
  #
  # :nodoc:
  class CoreTypeNames < ::Awsm::Text::NameSpace
    def initialize(@scope : Scope)
      super(@scope.tokens, "type")
    end

    def index : UInt32
      @scope.index(AST::CoreSort::Type)
    end
  end
end
