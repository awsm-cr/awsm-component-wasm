module Awsm::Component::Text
  # How the text format spells canonical built-ins.
  #
  # :nodoc:
  module CanonNames
    alias Builtin = AST::SimpleBuiltin | AST::ThreadBuiltin | AST::TypedBuiltin | AST::CopyBuiltin | AST::CancelBuiltin |
                    AST::ErrorContextBuiltin | AST::WaitableSetBuiltin

    # The namespaces of built-ins, by their spelling in the syntax tree.
    private PREFIXES = {
      "task", "subtask", "error-context", "waitable-set", "waitable", "backpressure", "thread", "resource", "stream", "future",
    }

    # The name of a built-in such as `stream.drop-readable`.
    def self.name(builtin : Builtin) : String
      case builtin
      when AST::ThreadBuiltin       then "thread.#{words(builtin)}"
      when AST::ErrorContextBuiltin then "error-context.#{words(builtin)}"
      when AST::WaitableSetBuiltin  then "waitable-set.#{words(builtin)}"
      else
        words = words(builtin)
        prefix = PREFIXES.find! { |prefix| words.starts_with?("#{prefix}-") }
        "#{prefix}.#{words.lchop(prefix).lchop('-')}"
      end
    end

    private def self.words(builtin : Builtin) : String
      builtin.to_s.underscore.tr("_", "-")
    end

    BY_NAME = begin
      names = {} of String => Builtin
      {AST::SimpleBuiltin, AST::ThreadBuiltin, AST::TypedBuiltin, AST::CopyBuiltin, AST::CancelBuiltin, AST::ErrorContextBuiltin,
       AST::WaitableSetBuiltin}.each &.each { |builtin| names[name(builtin)] = builtin }
      names
    end

    # The options that refer to a core definition.
    OPTIONS = {
      "memory"      => AST::CoreSort::Memory,
      "realloc"     => AST::CoreSort::Func,
      "post-return" => AST::CoreSort::Func,
      "callback"    => AST::CoreSort::Func,
    }

    ENCODINGS = {
      "string-encoding=utf8"         => AST::StringEncoding::UTF8,
      "string-encoding=utf16"        => AST::StringEncoding::UTF16,
      "string-encoding=latin1+utf16" => AST::StringEncoding::Latin1UTF16,
    }
  end
end
