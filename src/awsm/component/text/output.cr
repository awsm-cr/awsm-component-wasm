module Awsm::Component::Text
  # Writes indented clauses and the elements that all kinds of definitions share.
  #
  # :nodoc:
  class Output
    getter io : IO
    @depth = 0

    def initialize(@io : IO, @indent : String)
    end

    # Writes to an indented line of its own.
    def line(& : ->) : Nil
      @depth += 1
      @io << '\n'
      @depth.times { @io << @indent }
      yield
      @depth -= 1
    end

    # Writes a clause that starts with the keyword, after which `index` appears as
    # a comment. The parenthesis can be given with the keyword, for spacing.
    def clause(keyword : String, index : UInt32? = nil, & : ->) : Nil
      @io << '(' unless keyword.starts_with?(" (")
      @io << keyword
      @io << " (;" << index << ";)" if index
      yield
      @io << ')'
    end

    # Writes several lines that were indented for the start of a line.
    def nested(text : String) : Nil
      text.each_line(chomp: false) do |line|
        @io << line
        @depth.times { @io << @indent } if line.ends_with?('\n')
      end
    end

    def <<(char : Char) : self
      @io << char
      self
    end

    # Writes text that is part of the syntax. See `#quoted` for literals.
    def <<(text : String) : self
      @io << text
      self
    end

    def <<(index : UInt32) : self
      @io << index
      self
    end

    # Writes a string literal.
    def <<(bytes : Bytes) : self
      ::Awsm::Text::Printer.string(@io, bytes)
      self
    end

    def <<(type : AST::Primitive) : self
      @io << type.label
      self
    end

    def <<(name : AST::ExternName) : self
      self << name.name.to_slice
      { {"implements", name.implements}, {"version-suffix", name.version_suffix}, {"external-id", name.external_id} }.each do |keyword, value|
        clause(" (#{keyword}") { quoted(value) } if value
      end
      self
    end

    def <<(target : AST::SortIndex) : self
      @io << '(' << Sorts.label(target.sort) << ' ' << target.index << ')'
      self
    end

    # Writes a space and the name as a string literal.
    def quoted(name : String) : self
      self << ' ' << name.to_slice
    end
  end
end
