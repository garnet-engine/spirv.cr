require "spec"
require "../src/spirv"

# Builds a small, valid fragment shader whose layout the specs check exactly:
#
# ```glsl
# layout(set = 0, binding = 2) uniform Params {
#   vec4 tint;            // offset 0
#   float scale;          // offset 16
#   mat4 view;            // offset 32, column-major, stride 16
#   vec4 colors[3];       // offset 96, stride 16
# } params;
# layout(set = 1, binding = 1) uniform sampler2D image;
# layout(location = 2) in vec2 uv;
# layout(location = 0) out vec4 color;
# void main() { color = params.tint; }
# ```
module Fixture
  record Shader, bytes : Bytes, ids : Hash(Symbol, UInt32)

  def self.fragment(entry_name = "main") : Shader
    code = SPIRV::Assembler.new
    ids = {} of Symbol => UInt32
    %i[ext main void fn float vec2 vec4 mat4 int uint three zero colors params ptr_params params_var
      image sampled ptr_sampled image_var ptr_in_vec2 uv ptr_out_vec4 color ptr_vec4_uniform tint label
      frag_coord ptr_in_vec4].each { |name| ids[name] = code.id }
    code.emit(:capability, 1)
    code.emit(:memory_model, 0, 1)
    code.emit(:entry_point, 4, ids[:main], entry_name, ids[:uv], ids[:color], ids[:frag_coord])
    code.emit(:execution_mode, ids[:main], 7)
    code.emit(:name, ids[:main], entry_name)
    code.emit(:name, ids[:params], "Params")
    code.emit(:member_name, ids[:params], 0, "tint")
    code.emit(:member_name, ids[:params], 1, "scale")
    code.emit(:member_name, ids[:params], 2, "view")
    code.emit(:member_name, ids[:params], 3, "colors")
    code.emit(:name, ids[:params_var], "params")
    code.emit(:name, ids[:image_var], "image")
    code.emit(:name, ids[:uv], "uv")
    code.emit(:name, ids[:color], "color")
    code.emit(:decorate, ids[:params], 2)               # Block
    code.emit(:member_decorate, ids[:params], 0, 35, 0) # Offset
    code.emit(:member_decorate, ids[:params], 1, 35, 16)
    code.emit(:member_decorate, ids[:params], 2, 35, 32)
    code.emit(:member_decorate, ids[:params], 2, 5)     # ColMajor
    code.emit(:member_decorate, ids[:params], 2, 7, 16) # MatrixStride
    code.emit(:member_decorate, ids[:params], 3, 35, 96)
    code.emit(:decorate, ids[:colors], 6, 16)     # ArrayStride
    code.emit(:decorate, ids[:params_var], 34, 0) # DescriptorSet
    code.emit(:decorate, ids[:params_var], 33, 2) # Binding
    code.emit(:decorate, ids[:image_var], 34, 1)
    code.emit(:decorate, ids[:image_var], 33, 1)
    code.emit(:decorate, ids[:uv], 30, 2) # Location
    code.emit(:decorate, ids[:color], 30, 0)
    code.emit(:decorate, ids[:frag_coord], 11, 15) # BuiltIn FragCoord
    code.emit(:type_void, ids[:void])
    code.emit(:type_function, ids[:fn], ids[:void])
    code.emit(:type_float, ids[:float], 32)
    code.emit(:type_vector, ids[:vec2], ids[:float], 2)
    code.emit(:type_vector, ids[:vec4], ids[:float], 4)
    code.emit(:type_matrix, ids[:mat4], ids[:vec4], 4)
    code.emit(:type_int, ids[:int], 32, 1)
    code.emit(:type_int, ids[:uint], 32, 0)
    code.emit(:constant, ids[:uint], ids[:three], 3)
    code.emit(:constant, ids[:int], ids[:zero], 0)
    code.emit(:type_array, ids[:colors], ids[:vec4], ids[:three])
    code.emit(:type_struct, ids[:params], ids[:vec4], ids[:float], ids[:mat4], ids[:colors])
    code.emit(:type_pointer, ids[:ptr_params], 2, ids[:params])
    code.emit(:variable, ids[:ptr_params], ids[:params_var], 2)
    code.emit(:type_image, ids[:image], ids[:float], 1, 0, 0, 0, 1, 0)
    code.emit(:type_sampled_image, ids[:sampled], ids[:image])
    code.emit(:type_pointer, ids[:ptr_sampled], 0, ids[:sampled])
    code.emit(:variable, ids[:ptr_sampled], ids[:image_var], 0)
    code.emit(:type_pointer, ids[:ptr_in_vec2], 1, ids[:vec2])
    code.emit(:variable, ids[:ptr_in_vec2], ids[:uv], 1)
    code.emit(:type_pointer, ids[:ptr_in_vec4], 1, ids[:vec4])
    code.emit(:variable, ids[:ptr_in_vec4], ids[:frag_coord], 1)
    code.emit(:type_pointer, ids[:ptr_out_vec4], 3, ids[:vec4])
    code.emit(:variable, ids[:ptr_out_vec4], ids[:color], 3)
    code.emit(:type_pointer, ids[:ptr_vec4_uniform], 2, ids[:vec4])
    code.emit(:function, ids[:void], ids[:main], 0, ids[:fn])
    code.emit(:label, ids[:label])
    code.emit(:access_chain, ids[:ptr_vec4_uniform], ids[:tint], ids[:params_var], ids[:zero])
    loaded = code.id
    code.emit(:load, ids[:vec4], loaded, ids[:tint])
    code.emit(:store, ids[:color], loaded)
    code.emit(:return)
    code.emit(:function_end)
    Shader.new(code.to_bytes, ids)
  end
end
