module SPIRV
  # Static counts in one entry point's direct call graph. Includes all blocks
  # in each reachable function, irrespective of branch outcomes or trip counts.
  record InstructionStats, functions : Int32, histogram : Hash(UInt16, Int32) do
    def total : Int32
      histogram.values.sum
    end

    def count(op : Op) : Int32
      histogram.fetch(op.value, 0)
    end

    # Core sampling, fetch, gather and read operations, including sparse forms.
    def image_reads : Int32
      regular = Op::ImageSampleImplicitLod.value..Op::ImageRead.value
      sparse = Op::ImageSparseSampleImplicitLod.value..Op::ImageSparseDrefGather.value
      regular.sum { |op| histogram.fetch(op, 0) } +
        sparse.sum { |op| histogram.fetch(op, 0) } + count(Op::ImageSparseRead)
    end

    def image_writes : Int32
      count(Op::ImageWrite)
    end

    def branches : Int32
      count(Op::BranchConditional) + count(Op::Switch)
    end

    def loops : Int32
      count(Op::LoopMerge)
    end
  end

  class Module
    # Count each function body once, including each call instruction. Keep raw
    # opcode numbers so future extensions still contribute to the total.
    def instruction_stats(entry : EntryPoint) : InstructionStats
      bodies = function_bodies
      debug_sets = debug_instruction_sets
      histogram = Hash(UInt16, Int32).new(0)
      visited = Set(UInt32).new
      pending = [entry.function]
      while id = pending.pop?
        next unless visited.add?(id)
        body = bodies[id]? || raise Error.new("Missing function %#{id}")
        body.each do |index|
          instruction = @instructions[index]
          case instruction.op
          when Op::FunctionParameter, Op::Label, Op::Nop, Op::Line, Op::NoLine
            next
          when Op::ExtInst
            next if debug_sets.includes?(instruction.operands[2])
          when Op::FunctionCall
            pending << (instruction.operands[2]? || raise Error.new("Missing function call target"))
          end
          histogram[instruction.opcode] += 1
        end
      end
      InstructionStats.new(visited.size, histogram)
    end

    private def function_bodies : Hash(UInt32, Range(Int32, Int32))
      bodies = {} of UInt32 => Range(Int32, Int32)
      current = nil
      start = 0
      @instructions.each_with_index do |instruction, index|
        case instruction.opcode
        when Op::Function.value
          raise Error.new("Nested function") if current
          current = instruction.operands[1]? || raise Error.new("Missing function ID")
          raise Error.new("Duplicate function %#{current}") if bodies.has_key?(current)
          start = index + 1
        when Op::FunctionEnd.value
          raise Error.new("Unexpected function end") unless current
          bodies[current] = start...index
          current = nil
        end
      end
      raise Error.new("Unterminated function %#{current}") if current
      bodies
    end

    private def debug_instruction_sets : Set(UInt32)
      sets = Set(UInt32).new
      @instructions.each do |instruction|
        break if instruction.opcode == Op::Function.value
        next unless instruction.opcode == Op::ExtInstImport.value
        name = SPIRV.string(instruction.operands, 1)
        if name.starts_with?("NonSemantic.") || name == "OpenCL.DebugInfo.100" || name == "DebugInfo"
          sets << instruction.operands[0]
        end
      end
      sets
    end
  end
end
