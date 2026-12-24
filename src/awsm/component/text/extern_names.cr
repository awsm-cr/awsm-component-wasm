module Awsm::Component::Text
  # Reads the names of imports and exports.
  #
  # :nodoc:
  module ExternNames
    extend self

    # Reads a name and the attributes after it.
    def read(tokens : ::Awsm::Text::TokenStream) : AST::ExternName
      name = tokens.name
      attributes = {} of String => String
      while tokens.peek.kind.left_paren? && DeclaredNames::ATTRIBUTES.includes?(tokens.peek(1).text)
        tokens.next
        keyword = tokens.next
        tokens.fail("duplicate #{keyword} attribute", keyword) if attributes.has_key?(keyword.text)
        attributes[keyword.text] = tokens.name
        tokens.close
      end
      AST::ExternName.new(name, attributes["implements"]?, attributes["version-suffix"]?, attributes["external-id"]?)
    end

    # Reads the abbreviation `(keyword name)` at the start of a definition, where
    # `keyword` is `import` or `export`. Such a clause with anything after the
    # name is something else.
    def inline?(tokens : ::Awsm::Text::TokenStream, keyword : String) : AST::ExternName?
      return nil unless tokens.opening?(keyword) && tokens.peek(2).kind.string?
      start = tokens.position
      tokens.open(keyword)
      name = read(tokens)
      if tokens.closing?
        tokens.close
        return name
      end
      tokens.position = start
      nil
    end
  end
end
