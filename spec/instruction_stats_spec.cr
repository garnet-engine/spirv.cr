require "./spec_helper"

describe SPIRV::Module do
  it "counts only function body instructions in a compiled entry" do
    mod = SPIRV::Module.parse(Fixture.fragment.bytes)
    stats = mod.instruction_stats(mod.entry_points.first)
    stats.functions.should eq(1)
    stats.total.should eq(4)
    stats.count(SPIRV::Op::Load).should eq(1)
    stats.image_reads.should eq(0)
  end

  it "follows direct calls transitively, counting shared helpers once per entry" do
    code = SPIRV::Assembler.new
    main, other, helper, leaf = code.id, code.id, code.id, code.id
    code.emit(:entry_point, 4, main, "main")
    code.emit(:entry_point, 4, other, "other")
    code.emit(:function, 1, main, 0, 2)
    2.times { code.emit(:function_call, 1, code.id, helper) }
    code.emit(:return).emit(:function_end)
    code.emit(:function, 1, other, 0, 2)
    code.emit(:image_write).emit(:return).emit(:function_end)
    code.emit(:function, 1, leaf, 0, 2)
    code.emit(:image_read).emit(:return).emit(:function_end)
    code.emit(:function, 1, helper, 0, 2)
    code.emit(:function_call, 1, code.id, leaf)
    code.emit(:return).emit(:function_end)
    mod = SPIRV::Module.parse(code.to_bytes)
    stats = mod.instruction_stats(mod.entry_points.first)
    stats.functions.should eq(3)
    stats.total.should eq(7)
    stats.image_reads.should eq(1)
    stats.image_writes.should eq(0)
    mod.instruction_stats(mod.entry_points.last).image_writes.should eq(1)
  end

  it "distinguishes image access from queries and preserves unknown operations" do
    code = SPIRV::Assembler.new
    main = code.id
    code.emit(:entry_point, 4, main, "main")
    code.emit(:function, 1, main, 0, 2)
    [86, 87, 95, 97, 98, 99, 103, 305, 315, 316, 320, 60000].each do |opcode|
      code.emit(SPIRV::Op.new(opcode.to_u16))
    end
    code.emit(:branch).emit(:branch_conditional).emit(:switch).emit(:loop_merge)
    code.emit(:return).emit(:function_end)
    mod = SPIRV::Module.parse(code.to_bytes)
    stats = mod.instruction_stats(mod.entry_points.first)
    stats.image_reads.should eq(7)
    stats.image_writes.should eq(1)
    stats.branches.should eq(2)
    stats.loops.should eq(1)
    stats.histogram[60000_u16].should eq(1)
    stats.total.should eq(17)
  end

  it "skips nonsemantic instructions but retains extended math operations" do
    code = SPIRV::Assembler.new
    main, debug, math = code.id, code.id, code.id
    code.emit(:ext_inst_import, debug, "NonSemantic.Shader.DebugInfo.100")
    code.emit(:ext_inst_import, math, "GLSL.std.450")
    code.emit(:entry_point, 4, main, "main")
    code.emit(:function, 1, main, 0, 2)
    code.emit(:function_parameter, 1, code.id)
    code.emit(:label, code.id).emit(:line, 1, 2, 3).emit(:nop)
    code.emit(:ext_inst, 1, code.id, debug, 1)
    code.emit(:ext_inst, 1, code.id, math, 1)
    code.emit(:no_line).emit(:return).emit(:function_end)
    mod = SPIRV::Module.parse(code.to_bytes)
    stats = mod.instruction_stats(mod.entry_points.first)
    stats.count(SPIRV::Op::ExtInst).should eq(1)
    stats.total.should eq(2)
  end

  it "reports unresolved calls and incomplete functions instead of partial totals" do
    code = SPIRV::Assembler.new
    main = code.id
    code.emit(:entry_point, 4, main, "main")
    code.emit(:function, 1, main, 0, 2)
    code.emit(:function_call, 1, code.id, code.id)
    mod = SPIRV::Module.parse(code.to_bytes)
    expect_raises(SPIRV::Error, /Unterminated/) { mod.instruction_stats(mod.entry_points.first) }
    code.emit(:function_end)
    mod = SPIRV::Module.parse(code.to_bytes)
    expect_raises(SPIRV::Error, /Missing function/) { mod.instruction_stats(mod.entry_points.first) }
  end
end
