module Awsm::Component::Text
  # Reads and writes the names of sorts.
  #
  # :nodoc:
  module Sorts
    extend self

    COMPONENT = AST::Sort.values.to_h { |sort| {sort.label, sort} }
    CORE      = AST::CoreSort.values.to_h { |sort| {sort.label, sort} }

    # Reads a sort if one follows. `core` tells whether the `core` in front of
    # core sorts is implied, which leaves no way to name others.
    def read?(tokens : ::Awsm::Text::TokenStream, core : Bool = false) : AnySort?
      core ||= tokens.keyword?("core")
      token = tokens.peek
      return nil unless token.kind.atom?
      sort = core ? CORE[token.text]? : COMPONENT[token.text]?
      tokens.next if sort
      sort
    end

    # :ditto:
    def read(tokens : ::Awsm::Text::TokenStream, core : Bool = false) : AnySort
      read?(tokens, core) || tokens.unexpected
    end

    # The sort as written at the level of components.
    def label(sort : AnySort) : String
      sort.is_a?(AST::CoreSort) ? "core #{sort.label}" : sort.label
    end
  end
end
