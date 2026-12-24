module Awsm::Component::Text
  # Writes components in the text format.
  #
  # Every definition is written out by itself, and every reference as an index.
  # `Parser` and other tools read the text as an equivalent component, although
  # core modules may be encoded differently than they were.
  #
  # ```
  # component = Awsm::Component::Text::Parser.parse(%((component (import "f" (func)))))
  # puts Awsm::Component::Text::Printer.print(component)
  # # (component
  # #   (type (;0;) (func))
  # #   (import "f" (func (;0;) (type 0))))
  # ```
  class Printer
    @types : TypePrinter

    # Returns the text of *component*.
    def self.print(component : AST::Component) : String
      String.build { |io| new(io).print(component) }
    end

    # Writes to *io*, indenting each level by *indent*.
    def initialize(io : IO, indent : String = "  ")
      @output = Output.new(io, indent)
      @types = TypePrinter.new(@output)
    end

    # Writes *component* without a trailing newline.
    def print(component : AST::Component) : Nil
      @output.clause("component") { body(component) }
    end

    private def body(component : AST::Component) : Nil
      counter = Counter.new
      component.definitions.each do |definition|
        @output.line { definition(definition, counter) }
      end
    end

    private def definition(definition : AST::Definition, counter : Counter) : Nil
      case definition
      in AST::CustomSection
        @output.clause("@custom") { @output.quoted(definition.name) << ' ' << definition.data }
      in AST::CoreModule  then core_module(definition, counter)
      in AST::Component   then @output.clause("component", counter.next(AST::Sort::Component)) { body(definition) }
      in AST::TypeDef     then @types.type(definition, counter)
      in AST::CoreTypeDef then @types.core_type(definition, counter)
      in AST::Alias       then @types.alias(definition, counter)
      in AST::CoreInstantiate
        @output.clause("core instance", counter.next(AST::CoreSort::Instance)) { instantiate(definition) }
      in AST::CoreInlineInstance
        @output.clause("core instance", counter.next(AST::CoreSort::Instance)) { inline_exports(definition) }
      in AST::Instantiate    then @output.clause("instance", counter.next(AST::Sort::Instance)) { instantiate(definition) }
      in AST::InlineInstance then @output.clause("instance", counter.next(AST::Sort::Instance)) { inline_exports(definition) }
      in AST::CanonLift, AST::CoreFuncCanon
        CanonPrinter.new(@output, @types).canon(definition, counter)
      in AST::Start  then start(definition, counter)
      in AST::Import then @types.import(definition.name, definition.type, counter)
      in AST::Export then export(definition, counter)
      in AST::ValueDef
        @output.clause("value", counter.next(AST::Sort::Value)) do
          @output << ' ' << definition.type
          @output.clause(" (binary") { @output << ' ' << definition.encoded }
        end
      end
    end

    private def core_module(definition : AST::CoreModule, counter : Counter) : Nil
      # The first and last characters are the parentheses around `module`.
      text = ::Awsm::Text::Printer.print(definition.module)
      @output.clause("core module", counter.next(AST::CoreSort::Module)) { @output.nested(text[7...-1]) }
    end

    private def instantiate(definition : AST::CoreInstantiate) : Nil
      @output.clause(" (instantiate") do
        @output << ' ' << definition.module_index
        definition.args.each do |arg|
          @output.clause(" (with") { @output.quoted(arg.name) << " (instance " << arg.instance << ')' }
        end
      end
    end

    private def instantiate(definition : AST::Instantiate) : Nil
      @output.clause(" (instantiate") do
        @output << ' ' << definition.component
        definition.args.each do |arg|
          @output.clause(" (with") { @output.quoted(arg.name) << ' ' << arg.target }
        end
      end
    end

    private def inline_exports(definition : AST::CoreInlineInstance) : Nil
      definition.exports.each do |export|
        @output.clause(" (export") do
          @output.quoted(export.name) << " (" << export.target.sort.label << ' ' << export.target.index << ')'
        end
      end
    end

    private def inline_exports(definition : AST::InlineInstance) : Nil
      definition.exports.each do |export|
        @output.clause(" (export") { @output << ' ' << export.name << ' ' << export.target }
      end
    end

    private def export(definition : AST::Export, counter : Counter) : Nil
      @output.clause("export", counter.next(definition.target.sort)) do
        @output << ' ' << definition.name << ' ' << definition.target
        definition.type.try { |type| @types.extern_type(type, nil) }
      end
    end

    private def start(definition : AST::Start, counter : Counter) : Nil
      @output.clause("start") do
        @output << ' ' << definition.func
        definition.args.each { |index| @output << " (value " << index << ')' }
        definition.results.times { @output << " (result (value (;" << counter.next(AST::Sort::Value) << ";)))" }
      end
    end
  end

  # Counts the definitions of a scope, for the comments that show their indices.
  #
  # :nodoc:
  class Counter
    @counts = Hash(AnySort, UInt32).new(0_u32)

    def next(sort : AST::Sort) : UInt32
      add(sort)
    end

    def next(sort : AST::CoreSort) : UInt32
      add(sort)
    end

    private def add(sort : AnySort) : UInt32
      @counts[sort].tap { |index| @counts[sort] = index + 1 }
    end
  end
end
