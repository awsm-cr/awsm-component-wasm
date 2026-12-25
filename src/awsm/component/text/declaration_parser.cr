module Awsm::Component::Text
  # :nodoc:
  # Parses what component types and components have in common: type definitions
  # and aliases, which it adds to the scope, and declarations of imports and
  # exports.
  class DeclarationParser
    getter types : TypeParser
    getter core_types : CoreTypeParser

    @tokens : ::Awsm::Text::TokenStream

    def initialize(@scope : Scope)
      @tokens = @scope.tokens
      @types = TypeParser.new(@scope)
      @core_types = CoreTypeParser.new(@scope)
    end

    # Reads one declaration of a component or instance type. Returns nil when the
    # scope has emitted it already.
    def declaration(imports_allowed : Bool) : AST::Declaration?
      @tokens.unexpected unless @tokens.next.kind.left_paren?
      keyword = @tokens.keyword_token
      result = case keyword.text
               when "core"   then @core_types.definition?(@tokens.next) || @tokens.unexpected(@tokens.peek(-1))
               when "type"   then type_definition
               when "alias"  then alias_definition
               when "export" then AST::ExportDecl.new(ExternNames.read(@tokens), @types.extern_type)
               when "import"
                 @tokens.fail("instance types cannot have imports", keyword) unless imports_allowed
                 AST::ImportDecl.new(ExternNames.read(@tokens), @types.extern_type)
               else @tokens.unexpected(keyword)
               end
      @tokens.close
      result if result.is_a?(AST::ImportDecl | AST::ExportDecl)
    end

    # Reads the rest of `(type ...)`. The block reads what may follow the name.
    # Returns the type's index.
    def type_definition(& : ->) : UInt32
      id = @tokens.id?
      yield
      @scope.define(@types.definition(id.try(&.text)), id)
    end

    # :ditto:
    def type_definition : UInt32
      type_definition { }
    end

    # Reads the rest of `(alias ...)`.
    def alias_definition : UInt32
      keyword = @tokens.keyword_token
      case keyword.text
      when "outer"
        sort = sort_after(2)
        @tokens.fail("outer aliases cannot refer to a #{sort.label}", keyword) unless Scope.outer?(sort)
        count, index = @scope.outer_index(sort)
        define_alias { AST::OuterAlias.new(sort, count, index) }
      when "export"
        index, name = @scope.index(AST::Sort::Instance), @tokens.name
        define_alias { |sort| AST::ExportAlias.new(sort, index, name) }
      when "core"
        @tokens.keyword?("export") || @tokens.unexpected
        index, name = @scope.index(AST::CoreSort::Instance), @tokens.name
        define_alias do |sort|
          @tokens.fail("core instances have no #{sort.label} exports", keyword) unless sort.is_a?(AST::CoreSort)
          AST::CoreExportAlias.new(sort, index, name)
        end
      else @tokens.unexpected(keyword)
      end
    end

    # The sort that the clause after some tokens names.
    private def sort_after(ahead : Int32) : AnySort
      start = @tokens.position
      @tokens.position += ahead + 1
      sort = Sorts.read(@tokens)
      @tokens.position = start
      sort
    end

    # Reads `(sort id?)` and has the block make an alias of that sort.
    private def define_alias(& : AnySort -> AST::Alias) : UInt32
      @tokens.unexpected unless @tokens.next.kind.left_paren?
      sort = Sorts.read(@tokens)
      id = @tokens.id?
      @tokens.close
      @scope.define((yield sort), id)
    end
  end
end
