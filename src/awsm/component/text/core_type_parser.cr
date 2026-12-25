module Awsm::Component::Text
  # :nodoc:
  # Parses the core types of a scope.
  class CoreTypeParser
    private alias Import = ::Awsm::AST::Import

    @tokens : ::Awsm::Text::TokenStream

    def initialize(@scope : Scope)
      @tokens = @scope.tokens
      names = ::Awsm::Text::ModuleNames.new(@tokens, CoreTypeNames.new(@scope))
      @types = ::Awsm::Text::TypeParser.new(@tokens, names, @scope.core_types)
    end

    def value_type : ::Awsm::Types::ValueType
      @types.value_type
    end

    # Reads the rest of a definition, `(core type ...)` or `(core rec ...)`, after
    # the given keyword and adds it to the scope. Returns whether it is one.
    def definition?(keyword : ::Awsm::Text::Token) : Bool
      case keyword
      when .atom?("rec") then group
      when .atom?("type")
        if @tokens.peek(@tokens.peek.kind.id? ? 2 : 1).atom?("module")
          id = @tokens.id?
          @tokens.open("module")
          type = module_type(id.try(&.text))
          @tokens.close
          @scope.define(type, id)
        else
          single
        end
      else return false
      end
      true
    end

    private def single : Nil
      index = @scope.add(AST::CoreSort::Type, @tokens.id?)
      @scope.define(AST::CoreRecGroup.new([@types.definition(index)]))
    end

    private def group : Nil
      start = @tokens.position
      indices = names
      @tokens.position = start
      types = indices.map do |index|
        @tokens.open("type")
        type = @types.definition(index)
        @tokens.close
        type
      end
      @scope.define(AST::CoreRecGroup.new(types))
    end

    # Adds the types of a group to the scope, since they can refer to each other.
    private def names : Array(UInt32)
      indices = [] of UInt32
      while @tokens.open?("type")
        indices << @scope.add(AST::CoreSort::Type, @tokens.id?)
        depth = 1
        while depth > 0
          case @tokens.next.kind
          when .left_paren?, .annotation? then depth += 1
          when .right_paren?              then depth -= 1
          when .end_of_file?              then @tokens.unexpected
          end
        end
      end
      @tokens.unexpected unless @tokens.closing?
      indices
    end

    # Reads the type of a core module: `(type index)` or inline declarations.
    def module_type_use : UInt32
      if @tokens.opening?("type") && @tokens.index?(2) && @tokens.peek(3).kind.right_paren?
        @tokens.open("type")
        return @scope.index(AST::CoreSort::Type).tap { @tokens.close }
      end
      @scope.define(module_type(nil))
    end

    private def module_type(id : String?) : AST::CoreModuleType
      declarations = [] of AST::CoreModuleDecl
      scope = Scope.new(@tokens, @scope, id) do |definition|
        case definition
        when AST::CoreTypeDef
          declarations << (definition.type.as?(AST::CoreRecGroup) || @tokens.fail("module types cannot contain module types"))
        when AST::OuterAlias then declarations << AST::CoreTypeAlias.new(definition.count, definition.index)
        else                      @tokens.unexpected
        end
      end
      CoreTypeParser.new(scope).declarations(declarations)
      AST::CoreModuleType.new(declarations)
    end

    # Reads the declarations of a module type, which the scope belongs to.
    protected def declarations(into : Array(AST::CoreModuleDecl)) : Nil
      until @tokens.closing?
        @tokens.unexpected unless @tokens.next.kind.left_paren?
        keyword = @tokens.keyword_token
        case keyword.text
        when "import"
          module_name, name = @tokens.name, @tokens.name
          type = extern_type
          into << AST::CoreImportDecl.new(module_name, name, type)
        when "export"
          name = @tokens.name
          type = extern_type
          into << AST::CoreExportDecl.new(name, type)
        when "alias"
          @tokens.keyword?("outer") || @tokens.unexpected
          count, index = @scope.outer_index(AST::CoreSort::Type)
          @tokens.open("type")
          id = @tokens.id?
          @tokens.close
          @scope.define(AST::OuterAlias.new(AST::CoreSort::Type, count, index), id)
        else
          definition?(keyword) || @tokens.unexpected(keyword)
        end
        @tokens.close
      end
    end

    # Reads the type of an import or export of a module, `(sort id? type)`.
    private def extern_type : AST::CoreExternType
      @tokens.unexpected unless @tokens.next.kind.left_paren?
      keyword = @tokens.keyword_token
      @tokens.id?
      type = case keyword.text
             when "func"   then Import::FunctionImport.new(signature)
             when "table"  then Import::TableImport.new(@types.table_type)
             when "memory" then Import::MemoryImport.new(@types.memory_type)
             when "global" then Import::GlobalImport.new(@types.global_type)
             when "tag"    then Import::TagImport.new(::Awsm::Types::TagType.new(signature))
             else               @tokens.unexpected(keyword)
             end
      @tokens.close
      type
    end

    # Reads a type use. A signature without a type becomes a definition of the
    # scope.
    private def signature : UInt32
      types = @scope.core_types
      size = types.size
      index = @types.type_use(names_allowed: true).first
      if types.size > size
        @scope.imply(types[size])
      end
      index
    end
  end
end
