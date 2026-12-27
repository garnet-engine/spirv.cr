require "./spirv/opcodes"
require "./spirv/module"
require "./spirv/instruction_stats"
require "./spirv/assembler"
require "./spirv/transform"

# Reads and writes SPIR-V binary modules in pure Crystal.
#
# `SPIRV::Module.parse` decodes a module and reflects what shader tooling
# needs without a native dependency: entry points and their interface
# variables, locations and built-ins, descriptor sets and bindings, and
# uniform block layouts with member names and offsets.
#
# ```
# mod = SPIRV::Module.parse(File.open("mesh3d.frag.spv", "rb", &.getb_to_end))
# mod.entry_points.first.name                        # => "mesh3dFragment"
# mod.inputs(mod.entry_points.first).map(&.location) # => [0, 1, 2]
# mod.resources.find!(&.name.==("draw")).binding     # => 2
# ```
module SPIRV
  VERSION = "0.1.0"
  MAGIC   = 0x07230203_u32

  class Error < Exception
  end
end
