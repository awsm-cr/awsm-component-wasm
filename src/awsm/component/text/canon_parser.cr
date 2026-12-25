module Awsm::Component::Text
  # :nodoc:
  # Parses canonical definitions.
  class CanonParser
    @tokens : ::Awsm::Text::TokenStream

    def initialize(@scope : Scope, @types : TypeParser)
      @tokens = @scope.tokens
      @core_types = CoreTypeParser.new(@scope)
    end

    # Reads the rest of `lift ...` except for the type.
    def lift : {UInt32, AST::CanonOptions}
      {@scope.core_reference(:func), options}
    end

    # Reads a definition of a core function, `lower ...` or a built-in.
    def core_function : AST::CoreFuncCanon
      keyword = @tokens.keyword_token
      @tokens.unexpected(keyword) unless keyword.kind.atom?
      case name = keyword.text
      when "lower"                      then AST::CanonLower.new(@scope.reference(:func), options)
      when "task.return"                then AST::CanonTaskReturn.new(@types.result?, options)
      when "subtask.cancel"             then AST::CanonSubtaskCancel.new(async?)
      when "context.get", "context.set" then AST::CanonContext.new(name == "context.set", @core_types.value_type, @tokens.u32)
      when "thread.new-indirect"        then AST::CanonThreadNewIndirect.new(core_type, @scope.core_reference(:table))
      when "thread.spawn-ref"           then AST::CanonThreadSpawnRef.new(shared?, core_type)
      when "thread.spawn-indirect"
        AST::CanonThreadSpawnIndirect.new(shared?, core_type, @scope.core_reference(:table))
        # The specification has a hyphen in the name, wasm-tools an underscore.
      when "thread.available-parallelism", "thread.available_parallelism" then AST::CanonThreadParallelism.new(shared?)
      else
        builtin(CanonNames::BY_NAME[name]? || @tokens.unexpected(keyword))
      end
    end

    private def builtin(builtin : CanonNames::Builtin) : AST::CoreFuncCanon
      case builtin
      in AST::SimpleBuiltin       then AST::CanonSimple.new(builtin)
      in AST::ThreadBuiltin       then AST::CanonThread.new(builtin)
      in AST::TypedBuiltin        then AST::CanonTyped.new(builtin, type)
      in AST::CopyBuiltin         then AST::CanonCopy.new(builtin, type, options)
      in AST::CancelBuiltin       then AST::CanonCancel.new(builtin, type, async?)
      in AST::ErrorContextBuiltin then AST::CanonErrorContext.new(builtin, options)
      in AST::WaitableSetBuiltin
        @tokens.open("memory")
        memory = @scope.core_reference(:memory)
        @tokens.close
        AST::CanonWaitableSet.new(builtin, memory)
      end
    end

    private def type : UInt32
      @scope.reference(:type)
    end

    private def core_type : UInt32
      @scope.core_reference(:type)
    end

    private def async? : Bool
      @tokens.keyword?("async")
    end

    private def shared? : Bool
      @tokens.keyword?("shared")
    end

    private def options : AST::CanonOptions
      encoding = nil
      async = false
      indices = {} of String => UInt32
      loop do
        token = @tokens.peek
        if token.kind.atom? && (value = CanonNames::ENCODINGS[token.text]?)
          conflict("conflicting canonical options for string encoding") if encoding
          @tokens.next
          encoding = value
        elsif @tokens.keyword?("async")
          conflict("canonical option `async` is specified more than once") if async
          async = true
        elsif token.kind.left_paren? && @tokens.peek(1).kind.atom? && (sort = CanonNames::OPTIONS[(name = @tokens.peek(1).text)]?)
          conflict("canonical option `#{name}` is specified more than once") if indices.has_key?(name)
          @tokens.open(name)
          indices[name] = @scope.core_reference(sort)
          @tokens.close
        else
          break
        end
      end
      AST::CanonOptions.new(encoding, indices["memory"]?, indices["realloc"]?, indices["post-return"]?, async, indices["callback"]?)
    end

    # Well-formed, but invalid. The syntax tree holds each option once.
    private def conflict(message : String) : NoReturn
      raise ::Awsm::Error::ValidationError.new("#{@tokens.location}: #{message}")
    end
  end
end
