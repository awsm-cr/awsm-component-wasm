module Awsm::Component::Text
  # Writes types and what else can be part of them.
  #
  # :nodoc:
  class TypePrinter
    def initialize(@output : Output)
      @core = ::Awsm::Text::Printer.new(@output.io)
    end

    # Writes a `(type ...)` definition.
    def type(definition : AST::TypeDef, counter : Counter) : Nil
      @output.clause("type", counter.next(AST::Sort::Type)) do
        @output << ' '
        type(definition.type)
      end
    end

    private def type(type : AST::TypeDefinition) : Nil
      case type
      in AST::Primitive then @output << type
      in AST::RecordDef then fields("record", "field", type.fields)
      in AST::UnionDef  then fields("union", "case", type.cases)
      in AST::VariantDef
        @output.clause("variant") do
          type.cases.each { |item| @output.clause(" (case") { @output.quoted(item.name); optional(item.type) } }
        end
      in AST::ListDef
        @output.clause("list") do
          @output << ' ' << type.element
          type.length.try { |length| @output << ' ' << length }
        end
      in AST::MapDef    then @output.clause("map") { @output << ' ' << type.key << ' ' << type.value }
      in AST::TupleDef  then @output.clause("tuple") { type.types.each { |item| @output << ' ' << item } }
      in AST::FlagsDef  then @output.clause("flags") { type.labels.each { |label| @output.quoted(label) } }
      in AST::EnumDef   then @output.clause("enum") { type.labels.each { |label| @output.quoted(label) } }
      in AST::OptionDef then @output.clause("option") { @output << ' ' << type.type }
      in AST::ResultDef
        @output.clause("result") do
          optional(type.ok)
          type.error.try { |error| @output.clause(" (error") { @output << ' ' << error } }
        end
      in AST::OwnDef          then @output.clause("own") { @output << ' ' << type.resource }
      in AST::BorrowDef       then @output.clause("borrow") { @output << ' ' << type.resource }
      in AST::StreamDef       then @output.clause("stream") { optional(type.element) }
      in AST::FutureDef       then @output.clause("future") { optional(type.element) }
      in AST::FuncTypeDef     then function(type)
      in AST::ResourceTypeDef then resource(type)
      in AST::ScopeTypeDef    then scope(type)
      end
    end

    private def optional(type : AST::ValType?) : Nil
      @output << ' ' << type if type
    end

    private def fields(keyword : String, item : String, fields : Array(AST::Field)) : Nil
      @output.clause(keyword) do
        fields.each { |field| @output.clause(" (#{item}") { @output.quoted(field.name) << ' ' << field.type } }
      end
    end

    private def function(type : AST::FuncTypeDef) : Nil
      @output.clause("func") do
        @output << " async" if type.async
        type.params.each { |param| @output.clause(" (param") { @output.quoted(param.name) << ' ' << param.type } }
        result(type.result)
      end
    end

    # Writes a result clause if there is a result.
    def result(type : AST::ValType?) : Nil
      @output.clause(" (result") { @output << ' ' << type } if type
    end

    private def resource(type : AST::ResourceTypeDef) : Nil
      @output.clause("resource") do
        @output << " (rep " << type.rep.to_s << ')'
        type.destructor.try { |index| @output << " (dtor (core func " << index << "))" }
      end
    end

    private def scope(type : AST::ScopeTypeDef) : Nil
      counter = Counter.new
      @output.clause(type.kind.component? ? "component" : "instance") do
        type.declarations.each { |declaration| @output.line { declaration(declaration, counter) } }
      end
    end

    private def declaration(declaration : AST::Declaration, counter : Counter) : Nil
      case declaration
      in AST::CoreTypeDef then core_type(declaration, counter)
      in AST::TypeDef     then type(declaration, counter)
      in AST::Alias       then self.alias(declaration, counter)
      in AST::ImportDecl  then import(declaration.name, declaration.type, counter)
      in AST::ExportDecl  then import(declaration.name, declaration.type, counter, "export")
      end
    end

    # Writes an import, or a declaration of an import or export.
    def import(name : AST::ExternName, type : AST::ExternType, counter : Counter, keyword : String = "import") : Nil
      @output.clause(keyword) do
        @output << ' ' << name
        extern_type(type, counter)
      end
    end

    # Writes a space and the type of an import or export. The counter is that of
    # the scope in which this introduces a definition, if it does.
    def extern_type(type : AST::ExternType, counter : Counter?) : Nil
      sort = case type
             in AST::CoreModuleExtern then AST::CoreSort::Module
             in AST::FuncExtern       then AST::Sort::Func
             in AST::ValueExtern      then AST::Sort::Value
             in AST::TypeExtern       then AST::Sort::Type
             in AST::ComponentExtern  then AST::Sort::Component
             in AST::InstanceExtern   then AST::Sort::Instance
             end
      @output.clause(" (#{Sorts.label(sort)}", counter.try(&.next(sort))) do
        case type
        in AST::CoreModuleExtern, AST::FuncExtern, AST::ComponentExtern, AST::InstanceExtern
          @output << " (type " << type.type_index << ')'
        in AST::TypeExtern
          index = type.bound.index
          index ? (@output << " (eq " << index << ')') : (@output << " (sub resource)")
        in AST::ValueExtern
          index = type.bound.equal_to
          index ? (@output << " (eq " << index << ')') : optional(type.bound.type)
        end
      end
    end

    # Writes an alias.
    def alias(definition : AST::Alias, counter : Counter) : Nil
      @output.clause("alias") do
        case definition
        in AST::ExportAlias     then (@output << " export " << definition.instance).quoted(definition.name)
        in AST::CoreExportAlias then (@output << " core export " << definition.instance).quoted(definition.name)
        in AST::OuterAlias      then @output << " outer " << definition.count << ' ' << definition.index
        end
        @output.clause(" (#{Sorts.label(definition.sort)}", counter.next(definition.sort)) { }
      end
    end

    # Writes a `(core type ...)` or `(core rec ...)` definition.
    def core_type(definition : AST::CoreTypeDef, counter : Counter) : Nil
      case type = definition.type
      in AST::CoreRecGroup then core_group("core ", type, counter)
      in AST::CoreModuleType
        @output.clause("core type", counter.next(AST::CoreSort::Type)) do
          @output << ' '
          module_type(type)
        end
      end
    end

    private def core_group(prefix : String, group : AST::CoreRecGroup, counter : Counter) : Nil
      return core_type(prefix, group.types[0], counter) if group.types.size == 1
      @output.clause("#{prefix}rec") do
        group.types.each { |type| @output.line { core_type("", type, counter) } }
      end
    end

    private def core_type(prefix : String, type : ::Awsm::Types::SubType, counter : Counter) : Nil
      @output.clause("#{prefix}type", counter.next(AST::CoreSort::Type)) do
        @output << ' '
        @core.type_definition(type)
      end
    end

    private def module_type(type : AST::CoreModuleType) : Nil
      counter = Counter.new
      @output.clause("module") do
        type.declarations.each { |declaration| @output.line { module_declaration(declaration, counter) } }
      end
    end

    private def module_declaration(declaration : AST::CoreModuleDecl, counter : Counter) : Nil
      case declaration
      in AST::CoreRecGroup then core_group("", declaration, counter)
      in AST::CoreTypeAlias
        @output.clause("alias") do
          @output << " outer " << declaration.count << ' ' << declaration.index
          @output.clause(" (type", counter.next(AST::CoreSort::Type)) { }
        end
      in AST::CoreImportDecl
        @output.clause("import") { @output.quoted(declaration.module_name).quoted(declaration.name); core_extern_type(declaration.type) }
      in AST::CoreExportDecl
        @output.clause("export") { @output.quoted(declaration.name); core_extern_type(declaration.type) }
      end
    end

    private def core_extern_type(type : AST::CoreExternType) : Nil
      case type
      in ::Awsm::AST::Import::FunctionImport then @output << " (func (type " << type.type_idx << "))"
      in ::Awsm::AST::Import::TagImport      then @output << " (tag (type " << type.tag_type.type_idx << "))"
      in ::Awsm::AST::Import::TableImport    then @output << " (table " << type.table_type.to_s << ')'
      in ::Awsm::AST::Import::MemoryImport   then @output << " (memory " << type.mem_type.to_s << ')'
      in ::Awsm::AST::Import::GlobalImport   then @output << " (global " << type.global_type.to_s << ')'
      end
    end
  end
end
