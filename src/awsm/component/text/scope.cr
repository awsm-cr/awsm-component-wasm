module Awsm::Component::Text
  # The index spaces of a component or of a type with definitions of its own.
  #
  # References to exports of instances and to definitions of outer scopes, as
  # well as inline types, turn into definitions that the scope emits before the
  # one that contains them.
  #
  # :nodoc:
  class Scope
    # Bounds the nesting of components and types.
    MAX_DEPTH = 100

    # Bounds the length of a chain of types that a constant can have.
    MAX_TYPE_DEPTH = 1000

    # What any scope can contain.
    alias Implied = AST::TypeDef | AST::CoreTypeDef | AST::Alias

    include Types::Resolver

    getter tokens : ::Awsm::Text::TokenStream
    getter parent : Scope?

    # The core types so far. Module types leave a gap that no other type can be
    # confused with.
    getter core_types = ::Awsm::Types::TypeSection.new

    @depth : Int32
    @start : Int32

    # Every value type that the scope defines or refers to, once needed.
    @value_types = {} of UInt32 => Types::ValueType

    # Types that are being resolved.
    @resolving = 0

    # Where a type of the scope comes from, if the text tells.
    @type_origins = {} of UInt32 => {Scope, AST::TypeDefinition | UInt32}

    # `id` names the scope for outer aliases. The block receives the definitions
    # that the text only implies.
    def initialize(@tokens : ::Awsm::Text::TokenStream, @parent : Scope?, @id : String?, &@emit : Implied ->)
      @depth = @parent.try(&.depth.succ) || 1
      @tokens.fail("components and types are nested too deeply") if @depth > MAX_DEPTH
      @start = @tokens.position
      @spaces = Hash(AnySort, IndexSpace).new { |spaces, sort| spaces[sort] = IndexSpace.new }
    end

    protected getter depth
    protected getter id

    # Adds a definition that the caller takes care of and returns its index.
    def add(sort : AnySort, id : ::Awsm::Text::Token? = nil) : UInt32
      @spaces[sort].add(id.try(&.text)) || @tokens.fail("duplicate #{sort.label} #{id}", id || @tokens.peek)
    end

    # Emits a type definition and returns its index.
    def define(type : AST::TypeDefinition, id : ::Awsm::Text::Token? = nil) : UInt32
      @emit.call(AST::TypeDef.new(type))
      index = add(AST::Sort::Type, id)
      @type_origins[index] = {self, type}
      index
    end

    # Emits the type of a core module and returns its index.
    def define(type : AST::CoreModuleType, id : ::Awsm::Text::Token? = nil) : UInt32
      @emit.call(AST::CoreTypeDef.new(type))
      skip_core_type
      add(AST::CoreSort::Type, id)
    end

    # Emits a group of core types whose names were added before.
    def define(group : AST::CoreRecGroup) : Nil
      @core_types.add_group(group.types)
      @emit.call(AST::CoreTypeDef.new(group))
    end

    # Emits the core type that the parser of core types has just added.
    def imply(type : ::Awsm::Types::SubType) : Nil
      @emit.call(AST::CoreTypeDef.new(AST::CoreRecGroup.new([type])))
      add(AST::CoreSort::Type)
    end

    # Emits an alias and returns its index.
    def define(definition : AST::Alias, id : ::Awsm::Text::Token? = nil) : UInt32
      @emit.call(definition)
      skip_core_type if definition.sort == AST::CoreSort::Type
      index = add(definition.sort, id)
      if definition.is_a?(AST::OuterAlias) && definition.sort == AST::Sort::Type
        outer(definition.count).try { |scope| @type_origins[index] = {scope, definition.index} }
      end
      index
    end

    # Records that a type is the same as another one of this scope.
    def equate(index : UInt32, other : UInt32) : Nil
      @type_origins[index] = {self, other}
    end

    # Such a type is never what an inline signature stands for.
    private def skip_core_type : Nil
      none = [] of ::Awsm::Types::ValueType
      @core_types << ::Awsm::Types::SubType.new(::Awsm::Types::FuncType.new(none, none), final: false)
    end

    # Reads an index or name.
    def index(sort : AnySort) : UInt32
      return @tokens.u32 unless id = @tokens.id?
      find(sort, id) || find_outside(sort, id)
    end

    # Raises unless the name is only known outside of the scope.
    protected def find(sort : AnySort, id : ::Awsm::Text::Token) : UInt32?
      index = @spaces[sort].names[id.text]?
      return index if index || !declared.includes?({sort, id.text})
      location = @tokens.location(id)
      raise ::Awsm::Error::ValidationError.new("#{location}: #{sort.label} #{id} is used before its definition")
    end

    private getter declared : Set({AnySort, String}) do
      back = @tokens.position
      @tokens.position = @start
      names = DeclaredNames.new(@tokens).names
      @tokens.position = back
      names
    end

    private def find_outside(sort : AnySort, id : ::Awsm::Text::Token) : UInt32
      count = 0_u32
      scope = @parent
      while scope
        count += 1
        if index = scope.find(sort, id)
          unless Scope.outer?(sort)
            @tokens.fail("#{sort.label} #{id} belongs to an outer component, which only types, modules and components can be used from", id)
          end
          return define(AST::OuterAlias.new(sort, count, index), id)
        end
        scope = scope.parent
      end
      @tokens.fail("unknown #{sort.label} #{id}", id)
    end

    # Whether outer aliases can refer to the sort.
    def self.outer?(sort : AnySort) : Bool
      case sort
      in AST::Sort     then sort.type? || sort.component?
      in AST::CoreSort then sort.type? || sort.module?
      end
    end

    # The scope that many levels out, or nil.
    private def outer(count : UInt32) : Scope?
      scope = self.as(Scope?)
      count.times { scope = scope.try(&.parent) || return nil }
      scope
    end

    # Reads the two indices of an outer alias.
    def outer_index(sort : AnySort) : {UInt32, UInt32}
      named = @tokens.id?
      count = named ? count_to(named) : @tokens.u32
      return {count, @tokens.u32} unless id = @tokens.id?
      scope = outer(count) || @tokens.fail("outer count of #{count} is too large", id)
      {count, scope.find(sort, id) || @tokens.fail("unknown #{sort.label} #{id}", id)}
    end

    private def count_to(id : ::Awsm::Text::Token) : UInt32
      count = 0_u32
      scope = self.as(Scope?)
      while scope
        return count if scope.id == id.text
        count += 1
        scope = scope.parent
      end
      @tokens.fail("unknown outer component #{id}", id)
    end

    # Reads a reference to a component-level definition, `index` or
    # `(sort index)`.
    def reference(sort : AST::Sort) : UInt32
      return index(sort) if @tokens.index?
      @tokens.open(sort.label)
      path(sort).tap { @tokens.close }
    end

    # Reads a reference to a core definition, `index` or `(core sort index)`.
    def core_reference(sort : AST::CoreSort) : UInt32
      return index(sort) if @tokens.index?
      @tokens.open("core")
      @tokens.keyword?(sort.label) || @tokens.unexpected
      path(sort).tap { @tokens.close }
    end

    # Reads an index, or that of an instance and the name of an export.
    def path(sort : AnySort) : UInt32
      return index(sort) unless @tokens.peek(1).kind.string?
      if sort.is_a?(AST::CoreSort) && !sort.module?
        return define(AST::CoreExportAlias.new(sort, index(AST::CoreSort::Instance), @tokens.name))
      end
      index = index(AST::Sort::Instance)
      while @tokens.peek(1).kind.string?
        index = define(AST::ExportAlias.new(AST::Sort::Instance, index, @tokens.name))
      end
      define(AST::ExportAlias.new(sort, index, @tokens.name))
    end

    # The value type at the index, for reading constants.
    def value_type_at(index : UInt32) : Types::ValueType
      @value_types[index]? || begin
        @tokens.fail("the type of the value is too deep") if (@resolving += 1) > MAX_TYPE_DEPTH
        scope, type = @type_origins[index]? || unknown_type(index)
        resolved = case type
                   when UInt32              then scope.value_type_at(type)
                   when AST::DefinedValType then scope.resolve(type)
                   else                          unknown_type(index)
                   end
        @resolving -= 1
        @value_types[index] = resolved
      end
    end

    def resource_type_at(index : UInt32) : Types::ResourceType
      unknown_type(index)
    end

    private def unknown_type(index : UInt32) : NoReturn
      @tokens.fail("the definition of type #{index} is not known here, so the value has to be given as `(binary ...)`")
    end
  end
end
