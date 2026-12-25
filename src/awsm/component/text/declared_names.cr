module Awsm::Component::Text
  # :nodoc:
  # Finds the names that the definitions of a scope introduce.
  #
  # Only names that are not known where they are used need this, to tell names
  # of a later definition from those of an outer scope and from unknown ones.
  class DeclaredNames
    # Clauses between the name of an import or export and what it is.
    ATTRIBUTES = {"implements", "version-suffix", "external-id"}

    # Whether *token* starts such a clause.
    def self.attribute?(token : ::Awsm::Text::Token) : Bool
      token.kind.atom? && ATTRIBUTES.includes?(token.text)
    end

    getter names = Set({AnySort, String}).new

    # Reads definitions up to the end of the scope that `tokens` is in, and goes
    # back to where it was.
    def initialize(@tokens : ::Awsm::Text::TokenStream)
      start = @tokens.position
      until finished?
        @tokens.next.kind.left_paren? ? definition : nil
      end
      @tokens.position = start
    end

    private def finished? : Bool
      @tokens.closing? || @tokens.peek.kind.end_of_file?
    end

    private def definition : Nil
      keyword = @tokens.next.text
      case keyword
      when "export"
        id = @tokens.id?
        target = clauses.find { |position| !attribute?(position) }
        add(sort_at(target), id) if target
      when "import", "alias", "canon" then clauses.last?.try { |position| named(position) }
      when "start"                    then results
      when "rec"                      then clauses.each { |position| named(position, core: true) }
      when "core"
        if @tokens.keyword?("rec")
          clauses.each { |position| named(position, core: true) }
        else
          @tokens.position -= 1
          here
        end
      else
        @tokens.position -= 1
        here
      end
    end

    # A definition whose name follows its keyword.
    private def here : Nil
      named(@tokens.position)
      clauses
    end

    private def attribute?(position : Int32) : Bool
      at(position) { DeclaredNames.attribute?(@tokens.peek) }
    end

    # Adds the name of the clause whose keyword is at the position.
    private def named(position : Int32, core : Bool = false) : Nil
      at(position) do
        sort = Sorts.read?(@tokens, core)
        add(sort, @tokens.id?)
      end
    end

    private def sort_at(position : Int32) : AnySort?
      at(position) { Sorts.read?(@tokens) }
    end

    private def add(sort : AnySort?, id : ::Awsm::Text::Token?) : Nil
      @names << {sort, id.text} if sort && id
    end

    private def results : Nil
      clauses.each do |position|
        at(position) { named(@tokens.position) if @tokens.keyword?("result") && @tokens.next.kind.left_paren? }
      end
    end

    private def at(position : Int32, & : -> T) : T forall T
      back = @tokens.position
      @tokens.position = position
      result = yield
      @tokens.position = back
      result
    end

    # Reads the rest of a clause. Returns the positions of the keywords of the
    # clauses directly in it.
    private def clauses : Array(Int32)
      found = [] of Int32
      depth = 1
      while depth > 0
        case @tokens.next.kind
        when .left_paren?, .annotation?
          found << @tokens.position if depth == 1
          depth += 1
        when .right_paren? then depth -= 1
        when .end_of_file? then break
        end
      end
      found
    end
  end
end
