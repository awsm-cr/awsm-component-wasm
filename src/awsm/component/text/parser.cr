module Awsm::Component::Text
  # Parses components in the text format.
  #
  # Names are resolved to indices and then dropped. References that the text
  # abbreviates, inline types, and inline imports and exports all turn into the
  # definitions that they stand for. Annotations other than `(@custom ...)` are
  # ignored.
  #
  # ```
  # component = Awsm::Component::Text::Parser.parse(%((component (import "f" (func $f (param "x" u32))) (export "g" (func $f)))))
  # component.exports.first.name.name # => "g"
  # ```
  class Parser
    @tokens : ::Awsm::Text::TokenStream

    # Parses *source*, which holds one `(component ...)`; *filename* is for error
    # messages.
    #
    # Raises `Awsm::Text::ParserError` if it is malformed. Text that is
    # well-formed but has no binary form because it is invalid, for example
    # because it uses a name before its definition, raises
    # `Awsm::Error::ValidationError`. All other validation is up to
    # `Awsm::Component::Validator`.
    def self.parse(source : String, filename : String? = nil) : AST::Component
      tokens = ::Awsm::Text::TokenStream.new(source, filename)
      tokens.open("component")
      component = parse(tokens)
      tokens.close
      tokens.unexpected unless tokens.peek.kind.end_of_file?
      component
    end

    # Reads what follows the `(component` of a component that is part of a larger
    # text, up to its closing parenthesis.
    def self.parse(tokens : ::Awsm::Text::TokenStream) : AST::Component
      id = tokens.id?
      return Binary::Parser.parse(tokens.strings) if tokens.keyword?("binary")
      new(tokens, nil, id.try(&.text)).component
    end

    protected def initialize(@tokens, parent : Scope?, id : String?)
      @component = component = AST::Component.new
      @scope = Scope.new(@tokens, parent, id) { |definition| component << definition }
      @declarations = DeclarationParser.new(@scope)
      @types = @declarations.types
      @canon = CanonParser.new(@scope, @types)
      # Inline exports come after everything else.
      @exports = [] of AST::Export
    end

    protected def component : AST::Component
      until @tokens.closing?
        definition
      end
      @exports.each { |export| @component << export }
      @component
    end

    private def definition : Nil
      return custom_section if @tokens.peek.kind.annotation?
      @tokens.unexpected unless @tokens.next.kind.left_paren?
      keyword = @tokens.keyword_token
      case keyword.text
      when "core"      then core_definition
      when "component" then nested_component
      when "instance"  then instance
      when "alias"     then @declarations.alias_definition
      when "type"
        names = [] of AST::ExternName
        index = @declarations.type_definition { names = inline_exports }
        export(names, AST::Sort::Type, index)
      when "func"   then function
      when "canon"  then canon
      when "import" then import
      when "export" then export
      when "start"  then start
      when "value"  then value
      else               @tokens.unexpected(keyword)
      end
      @tokens.close
    end

    private def core_definition : Nil
      keyword = @tokens.keyword_token
      case keyword.text
      when "module"   then core_module
      when "instance" then core_instance
      when "func"     then core_function
      else                 @declarations.core_types.definition?(keyword) || @tokens.unexpected(keyword)
      end
    end

    # Reads the names under which a definition is exported.
    private def inline_exports : Array(AST::ExternName)
      names = [] of AST::ExternName
      while name = ExternNames.inline?(@tokens, "export")
        names << name
      end
      names
    end

    private def export(names : Array(AST::ExternName), sort : AnySort, index : UInt32) : Nil
      names.each { |name| @exports << AST::Export.new(name, AST::SortIndex.new(sort, index), nil) }
    end

    # Reads the name and exports at the start of a definition, and the rest of it
    # if it is an import. The block reads other definitions.
    private def exportable(sort : AnySort, & : ::Awsm::Text::Token? ->) : Nil
      id = @tokens.id?
      names = inline_exports
      if name = ExternNames.inline?(@tokens, "import")
        @component << AST::Import.new(name, @types.extern_type(sort))
        index = @scope.add(sort, id)
      else
        index = yield id
      end
      export(names, sort, index)
    end

    private def core_module : Nil
      exportable(AST::CoreSort::Module) do |id|
        parsed = ::Awsm::Text::Parser.new(@tokens).parse_fields
        @component << AST::CoreModule.new(::Awsm::Binary::Encoder.encode(parsed), parsed)
        @scope.add(AST::CoreSort::Module, id)
      end
    end

    private def nested_component : Nil
      exportable(AST::Sort::Component) do |id|
        @component << Parser.new(@tokens, @scope, id.try(&.text)).component
        @scope.add(AST::Sort::Component, id)
      end
    end

    private def core_instance : Nil
      id = @tokens.id?
      if @tokens.open?("instantiate")
        index = instantiated(AST::CoreSort::Module)
        args = arguments { |name| AST::CoreInstantiateArg.new(name, core_argument) }
        @tokens.close
        @component << AST::CoreInstantiate.new(index, args)
      else
        @component << core_inline_instance
      end
      @scope.add(AST::CoreSort::Instance, id)
    end

    # Reads a reference to the module or component to instantiate.
    private def instantiated(sort : AnySort) : UInt32
      return @scope.index(sort) if @tokens.index?
      @tokens.open(sort.label)
      @scope.path(sort).tap { @tokens.close }
    end

    private def arguments(& : String -> T) : Array(T) forall T
      args = [] of T
      while @tokens.open?("with")
        args << yield @tokens.name
        @tokens.close
      end
      args
    end

    private def core_argument : UInt32
      @tokens.open("instance")
      index = if @tokens.index?
                @scope.index(AST::CoreSort::Instance)
              else
                @component << core_inline_instance
                @scope.add(AST::CoreSort::Instance)
              end
      @tokens.close
      index
    end

    # Reads the exports of a core instance that is not made from a module.
    private def core_inline_instance : AST::CoreInlineInstance
      exports = [] of AST::CoreInlineExport
      while @tokens.open?("export")
        name = @tokens.name
        @tokens.unexpected unless @tokens.next.kind.left_paren?
        sort = Sorts.read(@tokens, core: true).as(AST::CoreSort)
        exports << AST::CoreInlineExport.new(name, AST::CoreSortIndex.new(sort, @scope.path(sort)))
        @tokens.close
        @tokens.close
      end
      AST::CoreInlineInstance.new(exports)
    end

    private def instance : Nil
      exportable(AST::Sort::Instance) do |id|
        if @tokens.open?("instantiate")
          index = instantiated(AST::Sort::Component)
          args = arguments { |name| AST::InstantiateArg.new(name, argument) }
          @tokens.close
          @component << AST::Instantiate.new(index, args)
        else
          @component << inline_instance
        end
        @scope.add(AST::Sort::Instance, id)
      end
    end

    private def argument : AST::SortIndex
      return target unless @tokens.opening?("instance") && !@tokens.index?(2)
      @tokens.open("instance")
      @component << inline_instance
      @tokens.close
      AST::SortIndex.new(AST::Sort::Instance, @scope.add(AST::Sort::Instance))
    end

    # Reads the exports of an instance that is not made from a component.
    private def inline_instance : AST::InlineInstance
      exports = [] of AST::InlineExport
      while @tokens.open?("export")
        exports << AST::InlineExport.new(ExternNames.read(@tokens), target)
        @tokens.close
      end
      AST::InlineInstance.new(exports)
    end

    # Reads a reference that states its sort.
    private def target : AST::SortIndex
      @tokens.unexpected unless @tokens.next.kind.left_paren?
      sort = Sorts.read(@tokens)
      index = @scope.path(sort)
      @tokens.close
      AST::SortIndex.new(sort, index)
    end

    # Reads a component function that is lifted or an alias in place.
    private def function : Nil
      exportable(AST::Sort::Func) do |id|
        if @tokens.open?("alias")
          @tokens.keyword?("export") || @tokens.unexpected
          index = @scope.define(AST::ExportAlias.new(AST::Sort::Func, @scope.index(AST::Sort::Instance), @tokens.name), id)
          @tokens.close
          next index
        end
        type = @types.func_type_use
        @tokens.open("canon")
        @tokens.keyword?("lift") || @tokens.unexpected
        core_func, options = @canon.lift
        @tokens.close
        @component << AST::CanonLift.new(core_func, options, type)
        @scope.add(AST::Sort::Func, id)
      end
    end

    # Reads a core function that is defined or an alias in place.
    private def core_function : Nil
      id = @tokens.id?
      if @tokens.open?("alias")
        @tokens.keyword?("core") || @tokens.unexpected
        @tokens.keyword?("export") || @tokens.unexpected
        @scope.define(AST::CoreExportAlias.new(AST::CoreSort::Func, @scope.index(AST::CoreSort::Instance), @tokens.name), id)
      else
        @tokens.open("canon")
        @component << @canon.core_function
        @scope.add(AST::CoreSort::Func, id)
      end
      @tokens.close
    end

    private def canon : Nil
      if @tokens.keyword?("lift")
        core_func, options = @canon.lift
        @tokens.open("func")
        id = @tokens.id?
        @component << AST::CanonLift.new(core_func, options, @types.func_type_use)
        @scope.add(AST::Sort::Func, id)
      else
        @component << @canon.core_function
        @tokens.open("core")
        @tokens.keyword?("func") || @tokens.unexpected
        @scope.add(AST::CoreSort::Func, @tokens.id?)
      end
      @tokens.close
    end

    private def import : Nil
      name = ExternNames.read(@tokens)
      type = @types.extern_type
      @component << AST::Import.new(name, type)
    end

    private def export : Nil
      id = @tokens.id?
      name = ExternNames.read(@tokens)
      target = target()
      type = @types.extern_type(declared: false) unless @tokens.closing?
      @component << AST::Export.new(name, target, type)
      index = @scope.add(target.sort, id)
      @scope.equate(index, target.index) if target.sort == AST::Sort::Type
    end

    private def start : Nil
      function = @scope.reference(:func)
      args = [] of UInt32
      while @tokens.open?("value")
        args << @scope.path(AST::Sort::Value)
        @tokens.close
      end
      ids = [] of ::Awsm::Text::Token?
      while @tokens.open?("result")
        @tokens.open("value")
        ids << @tokens.id?
        2.times { @tokens.close }
      end
      @component << AST::Start.new(function, args, ids.size.to_u32)
      ids.each { |id| @scope.add(AST::Sort::Value, id) }
    end

    private def value : Nil
      id = @tokens.id?
      type = @types.value_type
      encoded = ValueParser.new(@scope).encoded(type)
      @component << AST::ValueDef.new(type, encoded)
      @scope.add(AST::Sort::Value, id)
    end

    private def custom_section : Nil
      @tokens.next
      @component << AST::CustomSection.new(@tokens.name, @tokens.strings)
      @tokens.close
    end
  end
end
