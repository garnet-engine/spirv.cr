require "./spec_helper"

private def words(*values : UInt32) : Bytes
  Bytes.new(values.size * 4).tap do |bytes|
    values.each_with_index { |value, index| IO::ByteFormat::LittleEndian.encode(value, bytes[index * 4, 4]) }
  end
end

describe SPIRV::Module do
  it "reads the header" do
    mod = SPIRV::Module.parse(Fixture.fragment.bytes)
    mod.version.should eq({1_u8, 3_u8})
    mod.bound.should be > 30
  end

  it "reads entry points and their interfaces" do
    mod = SPIRV::Module.parse(Fixture.fragment("shade").bytes)
    entry = mod.entry_points.first
    entry.name.should eq("shade")
    entry.model.should eq(SPIRV::ExecutionModel::Fragment)
    inputs = mod.inputs(entry)
    inputs.map(&.name).should eq(["uv", ""])
    inputs[0].location.should eq(2)
    mod.type_name(inputs[0].type).should eq("float2")
    inputs[1].builtin.should eq(SPIRV::BuiltIn::FragCoord)
    inputs[1].location.should be_nil
    outputs = mod.outputs(entry)
    outputs.map { |output| {output.name, output.location} }.should eq([{"color", 0_u32}])
  end

  it "reflects resources by set and binding" do
    mod = SPIRV::Module.parse(Fixture.fragment.bytes)
    mod.resources.map { |resource| {resource.name, resource.kind, resource.set, resource.binding} }.should eq([
      {"params", SPIRV::Resource::Kind::UniformBlock, 0_u32, 2_u32},
      {"image", SPIRV::Resource::Kind::SampledImage, 1_u32, 1_u32},
    ])
    mod.type_name(mod.resources[1].type).should eq("sampler2D")
  end

  it "lays out uniform blocks from their decorations" do
    fixture = Fixture.fragment
    mod = SPIRV::Module.parse(fixture.bytes)
    block = mod.block(mod.resources.first.type.id)
    block.name.should eq("Params")
    block.members.map { |member| {member.name, member.offset, member.size, mod.type_name(member.type)} }.should eq([
      {"tint", 0_u32, 16_u32, "float4"},
      {"scale", 16_u32, 4_u32, "float"},
      {"view", 32_u32, 64_u32, "float4x4"},
      {"colors", 96_u32, 48_u32, "float4[3]"},
    ])
    block.members[2].matrix_stride.should eq(16)
    block.members[2].row_major.should be_false
    block.members[3].array_stride.should eq(16)
    block.size.should eq(144)
  end

  it "reads names, decorations and constants" do
    fixture = Fixture.fragment
    mod = SPIRV::Module.parse(fixture.bytes)
    mod.name(fixture.ids[:params_var]).should eq("params")
    mod.member_name(fixture.ids[:params], 1).should eq("scale")
    mod.decoration(fixture.ids[:params_var], SPIRV::Decoration::Binding).should eq([2_u32])
    mod.decoration(fixture.ids[:params_var], SPIRV::Decoration::Location).should be_nil
    mod.constant(fixture.ids[:three]).should eq(3)
    mod.variables.map(&.storage_class).uniq!.sort.should eq([
      SPIRV::StorageClass::UniformConstant, SPIRV::StorageClass::Input,
      SPIRV::StorageClass::Uniform, SPIRV::StorageClass::Output,
    ])
  end

  it "keeps every instruction" do
    mod = SPIRV::Module.parse(Fixture.fragment.bytes)
    mod.instructions.first.op.should eq(SPIRV::Op::Capability)
    mod.instructions.last.op.should eq(SPIRV::Op::FunctionEnd)
  end

  it "rejects malformed modules" do
    expect_raises(SPIRV::Error, /at least 20 bytes/) { SPIRV::Module.parse(Bytes.new(8)) }
    expect_raises(SPIRV::Error, /whole number of words/) { SPIRV::Module.parse(Bytes.new(22)) }
    expect_raises(SPIRV::Error, /magic/) { SPIRV::Module.parse(Bytes.new(20)) }
    expect_raises(SPIRV::Error, /zero word count/) { SPIRV::Module.parse(words(SPIRV::MAGIC, 0x10300_u32, 0_u32, 1_u32, 0_u32, 0_u32)) }
    expect_raises(SPIRV::Error, /past the end/) { SPIRV::Module.parse(words(SPIRV::MAGIC, 0x10300_u32, 0_u32, 1_u32, 0_u32, 0x00030011_u32)) }
  end

  it "rejects unterminated strings" do
    expect_raises(SPIRV::Error, /Unterminated/) { SPIRV.string(Slice[0x61616161_u32], 0) }
  end
end

describe SPIRV::Assembler do
  it "packs literal strings with a terminator" do
    SPIRV::Assembler.literal("").should eq([0_u32])
    SPIRV::Assembler.literal("abc").should eq([0x00636261_u32])
    SPIRV::Assembler.literal("abcd").should eq([0x64636261_u32, 0_u32])
  end

  it "round-trips through the reader" do
    code = SPIRV::Assembler.new({1_u8, 5_u8})
    id = code.id
    code.emit(:name, id, "a name longer than four bytes")
    code.emit(:type_float, id, 32)
    mod = SPIRV::Module.parse(code.to_bytes)
    mod.version.should eq({1_u8, 5_u8})
    mod.name(id).should eq("a name longer than four bytes")
    mod.type(id).width.should eq(32)
    mod.bound.should eq(id + 1)
  end
end

describe SPIRV::Transform do
  it "relaxes NaN-aware min, max and clamp to their plain forms" do
    code = SPIRV::Assembler.new
    glsl, other, void, float, fn, main, label, one, a, b, c, d = Array.new(12) { code.id }
    code.emit(:capability, 1)
    code.emit(:ext_inst_import, glsl, "GLSL.std.450")
    code.emit(:ext_inst_import, other, "NonSemantic.Example")
    code.emit(:memory_model, 0, 1)
    code.emit(:entry_point, 5, main, "main")
    code.emit(:type_void, void)
    code.emit(:type_float, float, 32)
    code.emit(:constant, float, one, 0x3f800000)
    code.emit(:type_function, fn, void)
    code.emit(:function, void, main, 0, fn)
    code.emit(:label, label)
    code.emit(:ext_inst, float, a, glsl, 80, one, one)      # NMax
    code.emit(:ext_inst, float, b, glsl, 79, one, one)      # NMin
    code.emit(:ext_inst, float, c, glsl, 81, one, one, one) # NClamp
    code.emit(:ext_inst, float, d, other, 80, one, one)     # another set's 80 stays
    code.emit(:return)
    code.emit(:function_end)
    relaxed = SPIRV::Module.parse(SPIRV::Transform.relax_nan_min_max(code.to_bytes))
    calls = relaxed.instructions.select(&.op.==(SPIRV::Op::ExtInst)).map { |instruction| {instruction.operands[2], instruction.operands[3]} }
    calls.should eq([{glsl, 40_u32}, {glsl, 37_u32}, {glsl, 43_u32}, {other, 80_u32}])
  end

  it "rejects malformed input" do
    expect_raises(SPIRV::Error) { SPIRV::Transform.relax_nan_min_max(Bytes.new(20)) }
  end
end
