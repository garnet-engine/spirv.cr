module SPIRV
  # Word-level rewrites of SPIR-V modules.
  module Transform
    # GLSL.std.450 instruction numbers.
    private RELAXED = {79_u32 => 37_u32, # NMin -> FMin
                       80_u32 => 40_u32, # NMax -> FMax
                       81_u32 => 43_u32} # NClamp -> FClamp

    # Returns a copy of *bytes* with GLSL.std.450 `NMin`, `NMax` and `NClamp`
    # replaced by `FMin`, `FMax` and `FClamp`.
    #
    # The N forms promise a result when one operand is NaN. GLSL and ESSL have
    # no such functions, so translators emulate them with extra `isnan` tests;
    # the F forms map to plain `min`, `max` and `clamp`. Use this only when
    # NaN operands need no particular result.
    def self.relax_nan_min_max(bytes : Bytes) : Bytes
      Module.parse(bytes) # validate the header and instruction stream first
      words = Slice(UInt32).new(bytes.size // 4) { |index| IO::ByteFormat::LittleEndian.decode(UInt32, bytes[index * 4, 4]) }
      sets = Set(UInt32).new
      position = 5
      while position < words.size
        count = (words[position] >> 16).to_i
        opcode = words[position] & 0xffff
        if opcode == Op::ExtInstImport.value && SPIRV.string(words[position + 2, count - 2], 0) == "GLSL.std.450"
          sets << words[position + 1]
        elsif opcode == Op::ExtInst.value && sets.includes?(words[position + 3])
          # Operands: result type, result, set, instruction, arguments...
          if relaxed = RELAXED[words[position + 4]]?
            words[position + 4] = relaxed
          end
        end
        position += count
      end
      Bytes.new(bytes.size).tap do |result|
        words.each_with_index { |word, index| IO::ByteFormat::LittleEndian.encode(word, result[index * 4, 4]) }
      end
    end
  end
end
