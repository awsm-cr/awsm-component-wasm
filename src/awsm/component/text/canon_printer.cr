module Awsm::Component::Text
  # Writes canonical definitions.
  #
  # :nodoc:
  class CanonPrinter
    def initialize(@output : Output, @types : TypePrinter)
    end

    # Writes a `(canon ...)` definition.
    def canon(canon : AST::CanonLift | AST::CoreFuncCanon, counter : Counter) : Nil
      @output.clause("canon") do
        @output << ' '
        if canon.is_a?(AST::CanonLift)
          @output << "lift (core func " << canon.core_func << ')'
          options(canon.options)
          @output.clause(" (func", counter.next(AST::Sort::Func)) { @output << " (type " << canon.type_index << ')' }
        else
          core_function(canon)
          @output.clause(" (core func", counter.next(AST::CoreSort::Func)) { }
        end
      end
    end

    private def core_function(canon : AST::CoreFuncCanon) : Nil
      case canon
      in AST::CanonLower
        @output << "lower (func " << canon.func << ')'
        options(canon.options)
      in AST::CanonTaskReturn
        @output << "task.return"
        @types.result(canon.result)
        options(canon.options)
      in AST::CanonSimple, AST::CanonThread
        @output << CanonNames.name(canon.builtin)
      in AST::CanonTyped
        typed(canon)
      in AST::CanonCopy
        typed(canon)
        options(canon.options)
      in AST::CanonCancel
        typed(canon)
        @output << " async" if canon.async
      in AST::CanonErrorContext
        @output << CanonNames.name(canon.builtin)
        options(canon.options)
      in AST::CanonWaitableSet
        @output << CanonNames.name(canon.builtin) << " (memory (core memory " << canon.memory << "))"
      in AST::CanonSubtaskCancel
        @output << "subtask.cancel"
        @output << " async" if canon.async
      in AST::CanonContext
        @output << (canon.set ? "context.set " : "context.get ") << canon.type.to_s << ' ' << canon.slot
      in AST::CanonThreadNewIndirect
        @output << "thread.new-indirect"
        core_type(canon.type_index)
        table(canon.table)
      in AST::CanonThreadSpawnRef
        shared("thread.spawn-ref", canon.shared)
        core_type(canon.type_index)
      in AST::CanonThreadSpawnIndirect
        shared("thread.spawn-indirect", canon.shared)
        core_type(canon.type_index)
        table(canon.table)
      in AST::CanonThreadParallelism
        shared("thread.available-parallelism", canon.shared)
      end
    end

    private def typed(canon : AST::CanonTyped | AST::CanonCopy | AST::CanonCancel) : Nil
      @output << CanonNames.name(canon.builtin) << ' ' << canon.type_index
    end

    private def shared(name : String, shared : Bool) : Nil
      @output << name
      @output << " shared" if shared
    end

    private def core_type(index : UInt32) : Nil
      @output << " (core type " << index << ')'
    end

    private def table(index : UInt32) : Nil
      @output << " (core table " << index << ')'
    end

    private def options(options : AST::CanonOptions) : Nil
      options.string_encoding.try { |encoding| @output << ' ' << CanonNames::ENCODINGS.key_for(encoding) }
      @output << " async" if options.async
      indices = {"memory" => options.memory, "realloc" => options.realloc, "post-return" => options.post_return, "callback" => options.callback}
      indices.each do |name, index|
        @output << " (" << name << " (core " << CanonNames::OPTIONS[name].label << ' ' << index << "))" if index
      end
    end
  end
end
