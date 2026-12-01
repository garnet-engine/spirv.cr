module SPIRV
  # Builds a SPIR-V module word by word.
  #
  # Useful for tests and tools that need exact, minimal modules:
  #
  # ```
  # code = SPIRV::Assembler.new
  # float = code.id
  # code.emit(:type_float, float, 32)
  # bytes = code.to_bytes
  # ```
  #
  # The assembler does not validate; pair it with a validator when the result
  # must be a legal shader.
  class Assembler
    getter version : Tuple(UInt8, UInt8)
    @words = [] of UInt32
    @next_id = 1_u32

    def initialize(@version = {1_u8, 3_u8}, @generator = 0_u32)
    end

    # Allocates a fresh result ID.
    def id : UInt32
      @next_id.tap { @next_id += 1 }
    end

    # Appends one instruction. Operands may be words or literal strings.
    def emit(op : Op, *operands : Int | String) : self
      words = [] of UInt32
      operands.each do |operand|
        case operand
        in String then words.concat(Assembler.literal(operand))
        in Int    then words << operand.to_u32
        end
      end
      append(op, words)
    end

    # Appends an instruction without operands, such as `OpReturn`.
    def emit(op : Op) : self
      append(op, [] of UInt32)
    end

    private def append(op : Op, words : Array(UInt32)) : self
      raise ArgumentError.new("Instruction #{op} is too long") if words.size + 1 > 0xffff
      @words << (((words.size + 1).to_u32 << 16) | op.value.to_u32)
      @words.concat(words)
      self
    end

    # The words of a null-terminated, zero-padded literal string.
    def self.literal(text : String) : Array(UInt32)
      bytes = text.to_slice
      Array(UInt32).new(SPIRV.string_words(text)) do |index|
        word = 0_u32
        4.times do |shift|
          position = index * 4 + shift
          word |= bytes[position].to_u32 << (shift * 8) if position < bytes.size
        end
        word
      end
    end

    # The finished module, header included.
    def to_bytes : Bytes
      header = [MAGIC, (@version[0].to_u32 << 16) | (@version[1].to_u32 << 8), @generator, @next_id, 0_u32]
      words = header + @words
      Bytes.new(words.size * 4).tap do |bytes|
        words.each_with_index { |word, index| IO::ByteFormat::LittleEndian.encode(word, bytes[index * 4, 4]) }
      end
    end
  end
end
