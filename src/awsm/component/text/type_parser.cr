module Awsm::Component::Text
  # :nodoc:
  # Parses the types of a scope.
  class TypeParser
    # Bounds the nesting of value types.
    MAX_DEPTH = 100

    PRIMITIVES = AST::Primitive.values.to_h { |type| {type.label, type} }

    @tokens : ::Awsm::Text::TokenStream
    @depth = 0

    def initialize(@scope : Scope)
      @tokens = @scope.tokens
      @core = CoreTypeParser.new(@scope)
    end

    # Reads the contents of a `(type ...)` definition after its name.
    def definition(id : String? = nil) : AST::TypeDefinition
      if type = primitive?
        return type
      end
      @tokens.unexpected unless @tokens.next.kind.left_paren?
      type = case
             when @tokens.keyword?("func")      then func_type
             when @tokens.keyword?("component") then scope_type(:component, id)
             when @tokens.keyword?("instance")  then scope_type(:instance, id)
             when @tokens.keyword?("resource")  then resource_type
             else                                    defined_type
             end
      @tokens.close
      type
    end

    private def primitive? : AST::Primitive?
      token = @tokens.peek
      type = PRIMITIVES[token.text]? if token.kind.atom?
      @tokens.next if type
      type
    end

    # Reads a value type. Inline types become definitions of the scope.
    def value_type : AST::ValType
      return @scope.reference(:type) if @tokens.index? || @tokens.opening?("type")
      if type = primitive?
        return type
      end
      @tokens.unexpected unless @tokens.next.kind.left_paren?
      type = defined_type
      @tokens.close
      @scope.define(type)
    end

    private def defined_type : AST::DefinedValType
      @depth += 1
      @tokens.fail("types are nested too deeply") if @depth > MAX_DEPTH
      keyword = @tokens.keyword_token
      type = case keyword.text
             when "record"  then AST::RecordDef.new(fields("field"))
             when "variant" then AST::VariantDef.new(clauses("case") { AST::Case.new(@tokens.name, optional_type) })
             when "union"   then AST::UnionDef.new(fields("case"))
             when "list"    then AST::ListDef.new(value_type, (@tokens.u32 if @tokens.number?))
             when "map"     then AST::MapDef.new(value_type, value_type)
             when "tuple"   then AST::TupleDef.new(until_closing { value_type })
             when "flags"   then AST::FlagsDef.new(until_closing { @tokens.name })
             when "enum"    then AST::EnumDef.new(until_closing { @tokens.name })
             when "option"  then AST::OptionDef.new(value_type)
             when "result"  then result_type
             when "own"     then AST::OwnDef.new(@scope.reference(:type))
             when "borrow"  then AST::BorrowDef.new(@scope.reference(:type))
             when "stream"  then AST::StreamDef.new(optional_type)
             when "future"  then AST::FutureDef.new(optional_type)
             else                @tokens.unexpected(keyword)
             end
      @depth -= 1
      type
    end

    private def until_closing(& : -> T) : Array(T) forall T
      items = [] of T
      until @tokens.closing?
        items << yield
      end
      items
    end

    private def clauses(keyword : String, & : -> T) : Array(T) forall T
      until_closing do
        @tokens.open(keyword)
        item = yield
        @tokens.close
        item
      end
    end

    private def fields(keyword : String) : Array(AST::Field)
      clauses(keyword) { AST::Field.new(@tokens.name, value_type) }
    end

    private def optional_type : AST::ValType?
      value_type unless @tokens.closing?
    end

    private def result_type : AST::ResultDef
      ok = @tokens.opening?("error") ? nil : optional_type
      return AST::ResultDef.new(ok, nil) unless @tokens.open?("error")
      error = value_type
      @tokens.close
      AST::ResultDef.new(ok, error)
    end

    # Reads the signature of a function.
    def func_type : AST::FuncTypeDef
      async = @tokens.keyword?("async")
      params = [] of AST::Field
      while @tokens.open?("param")
        params << AST::Field.new(@tokens.name, value_type)
        @tokens.close
      end
      AST::FuncTypeDef.new(params, result?, async)
    end

    # Reads a `(result type)` clause if there is one.
    def result? : AST::ValType?
      return nil unless @tokens.open?("result")
      value_type.tap { @tokens.close }
    end

    private def resource_type : AST::ResourceTypeDef
      @tokens.open("rep")
      rep = @core.value_type
      @tokens.close
      return AST::ResourceTypeDef.new(rep, nil) unless @tokens.open?("dtor")
      destructor = @scope.core_reference(:func)
      @tokens.close
      AST::ResourceTypeDef.new(rep, destructor)
    end

    # Reads the declarations of a component or instance type.
    private def scope_type(kind : AST::ScopeTypeDef::Kind, id : String?) : AST::ScopeTypeDef
      declarations = [] of AST::Declaration
      scope = Scope.new(@tokens, @scope, id) { |definition| declarations << definition }
      parser = DeclarationParser.new(scope)
      until @tokens.closing?
        parser.declaration(kind.component?).try { |declaration| declarations << declaration }
      end
      AST::ScopeTypeDef.new(kind, declarations)
    end

    # Reads the type of an import or export, `(sort id? type)`, and adds what it
    # describes to the scope if it is a declaration of the scope.
    def extern_type(declared : Bool = true) : AST::ExternType
      @tokens.unexpected unless @tokens.next.kind.left_paren?
      sort = Sorts.read(@tokens)
      id = @tokens.id? if declared
      type = extern_type(sort)
      @tokens.close
      declare(sort, type, id) if declared
      type
    end

    private def declare(sort : AnySort, type : AST::ExternType, id : ::Awsm::Text::Token?) : Nil
      index = @scope.add(sort, id)
      return unless type.is_a?(AST::TypeExtern) && (other = type.bound.index)
      @scope.equate(index, other)
    end

    # Reads what follows the sort and name of an import.
    def extern_type(sort : AnySort) : AST::ExternType
      case sort
      when AST::CoreSort::Module then AST::CoreModuleExtern.new(@core.module_type_use)
      when AST::Sort::Func       then AST::FuncExtern.new(func_type_use)
      when AST::Sort::Component  then AST::ComponentExtern.new(type_use { scope_type(:component, nil) })
      when AST::Sort::Instance   then AST::InstanceExtern.new(type_use { scope_type(:instance, nil) })
      when AST::Sort::Type       then AST::TypeExtern.new(type_bound)
      when AST::Sort::Value      then AST::ValueExtern.new(value_bound)
      else                            @tokens.fail("a #{Sorts.label(sort)} cannot be imported or exported")
      end
    end

    # Reads the type of a function: `(type index)` or an inline signature.
    def func_type_use : UInt32
      type_use { func_type }
    end

    # The block reads an inline type.
    private def type_use(& : -> AST::TypeDefinition) : UInt32
      reference = @tokens.opening?("type") && @tokens.index?(2) && (@tokens.peek(3).kind.right_paren? || @tokens.peek(3).kind.string?)
      reference ? @scope.reference(:type) : @scope.define(yield)
    end

    private def type_bound : AST::TypeBound
      if @tokens.open?("sub")
        @tokens.keyword?("resource") || @tokens.unexpected
        index = nil
      else
        @tokens.open("eq")
        index = @scope.reference(:type)
      end
      @tokens.close
      AST::TypeBound.new(index)
    end

    private def value_bound : AST::ValueBound
      return AST::ValueBound.new(nil, value_type) unless @tokens.open?("eq")
      index = @scope.reference(:value)
      @tokens.close
      AST::ValueBound.new(index, nil)
    end
  end
end
