-- CircuitVerse HDL standard library (VeriLite source). Used by the logic-gate editor, the CPU builder
-- and FPGA projects. Modules are prepended to a design only when referenced.
local Lib = {}

Lib.Modules = {
	ohm_mux2 = [[
module ohm_mux2 #(parameter W = 1) (input [W-1:0] a, input [W-1:0] b, input sel, output [W-1:0] y);
  assign y = sel ? b : a;
endmodule]],
	ohm_dff = [[
module ohm_dff(input clk, input d, input rst, output reg q);
  always @(posedge clk) begin
    if (rst) q <= 1'b0; else q <= d;
  end
endmodule]],
	ohm_reg = [[
module ohm_reg #(parameter W = 4) (input clk, input en, input rst, input [W-1:0] d, output reg [W-1:0] q);
  always @(posedge clk) begin
    if (rst) q <= 0;
    else if (en) q <= d;
  end
endmodule]],
	ohm_counter = [[
module ohm_counter #(parameter W = 4) (input clk, input en, input rst, output reg [W-1:0] q, output carry);
  assign carry = en & (&q);
  always @(posedge clk) begin
    if (rst) q <= 0;
    else if (en) q <= q + 1;
  end
endmodule]],
	ohm_adder = [[
module ohm_adder #(parameter W = 4) (input [W-1:0] a, input [W-1:0] b, input cin, output [W-1:0] s, output cout);
  assign {cout, s} = a + b + cin;
endmodule]],
	ohm_decoder2 = [[
module ohm_decoder2(input [1:0] a, input en, output [3:0] y);
  assign y = en ? (4'b0001 << a) : 4'b0000;
endmodule]],
	ohm_ram = [[
module ohm_ram #(parameter AW = 4, parameter DW = 4) (input clk, input we, input [AW-1:0] addr, input [DW-1:0] din, output [DW-1:0] dout);
  reg [DW-1:0] mem [0:(1<<AW)-1];
  assign dout = mem[addr];
  always @(posedge clk) if (we) mem[addr] <= din;
endmodule]],
	ohm_clkdiv = [[
module ohm_clkdiv #(parameter N = 10) (input clk, input rst, output reg tick);
  reg [15:0] c;
  always @(posedge clk) begin
    if (rst) begin c <= 0; tick <= 0; end
    else if (c == N - 1) begin c <= 0; tick <= 1; end
    else begin c <= c + 1; tick <= 0; end
  end
endmodule]],
	ohm_debounce = [[
module ohm_debounce #(parameter N = 4) (input clk, input btn, output reg clean);
  reg [7:0] cnt;
  always @(posedge clk) begin
    if (btn == clean) cnt <= 0;
    else if (cnt == N - 1) begin clean <= btn; cnt <= 0; end
    else cnt <= cnt + 1;
  end
endmodule]],
	ohm_hex7 = [[
module ohm_hex7(input [3:0] d, output reg [6:0] seg);
  // segment order {g,f,e,d,c,b,a}, active high
  always @(*) begin
    case (d)
      4'h0: seg = 7'b0111111; 4'h1: seg = 7'b0000110; 4'h2: seg = 7'b1011011; 4'h3: seg = 7'b1001111;
      4'h4: seg = 7'b1100110; 4'h5: seg = 7'b1101101; 4'h6: seg = 7'b1111101; 4'h7: seg = 7'b0000111;
      4'h8: seg = 7'b1111111; 4'h9: seg = 7'b1101111; 4'hA: seg = 7'b1110111; 4'hB: seg = 7'b1111100;
      4'hC: seg = 7'b0111001; 4'hD: seg = 7'b1011110; 4'hE: seg = 7'b1111001; default: seg = 7'b1110001;
    endcase
  end
endmodule]],
	-- OHM-8 CPU building blocks ---------------------------------------------------------------
	ohm8_alu = [[
module ohm8_alu(input [3:0] op, input [7:0] a, input [7:0] b, output reg [7:0] y, output reg carry, output zero);
  // op: 4 ADD, 5 SUB, 6 ADD(imm), 7 AND, 8 OR, 9 XOR, others pass b
  assign zero = (y == 8'd0);
  always @(*) begin
    carry = 1'b0;
    case (op)
      4'h4, 4'h6: {carry, y} = a + b;
      4'h5: begin y = a - b; carry = (a < b); end
      4'h7: y = a & b;
      4'h8: y = a | b;
      4'h9: y = a ^ b;
      default: y = b;
    endcase
  end
endmodule]],
	ohm8_pc = [[
module ohm8_pc(input clk, input rst, input inc, input load, input [7:0] target, output reg [7:0] pc);
  always @(posedge clk) begin
    if (rst) pc <= 8'd0;
    else if (load) pc <= target;
    else if (inc) pc <= pc + 1;
  end
endmodule]],
	ohm8_cpu = [[
module ohm8_cpu(input clk, input rst, input [7:0] in_port, output reg [7:0] out_port, output reg halted,
                output [7:0] pc_dbg, output [7:0] a_dbg, output [1:0] state_dbg);
  // OHM-8: 8-bit accumulator CPU, 256 bytes of unified memory, 2-byte instructions.
  reg [7:0] mem [0:255];
  reg [7:0] a, ir, opr;
  reg z, c;
  reg [1:0] state;      // 0 = fetch opcode, 1 = fetch operand, 2 = execute
  wire [7:0] pc;
  wire [7:0] mval = mem[opr];
  wire imm = (ir[3:0] == 4'h2) | (ir[3:0] == 4'h6);
  wire [7:0] y;
  wire alu_c, alu_z;
  reg pc_inc, pc_load;
  reg [7:0] pc_target;
  ohm8_alu alu(.op(ir[3:0]), .a(a), .b(imm ? opr : mval), .y(y), .carry(alu_c), .zero(alu_z));
  ohm8_pc pcu(.clk(clk), .rst(rst), .inc(pc_inc), .load(pc_load), .target(pc_target), .pc(pc));
  assign pc_dbg = pc;
  assign a_dbg = a;
  assign state_dbg = state;
  always @(*) begin
    pc_inc = 1'b0; pc_load = 1'b0; pc_target = opr;
    if (!halted && !rst) begin
      if (state == 2'd0 || state == 2'd1) pc_inc = 1'b1;
      if (state == 2'd2) begin
        if (ir[3:0] == 4'hA) pc_load = 1'b1;
        if (ir[3:0] == 4'hB && z) pc_load = 1'b1;
        if (ir[3:0] == 4'hC && c) pc_load = 1'b1;
      end
    end
  end
  always @(posedge clk) begin
    if (rst) begin
      a <= 0; state <= 0; halted <= 0; z <= 0; c <= 0; out_port <= 0; ir <= 0; opr <= 0;
    end else if (!halted) begin
      case (state)
        2'd0: begin ir <= mem[pc]; state <= 2'd1; end
        2'd1: begin opr <= mem[pc]; state <= 2'd2; end
        default: begin
          state <= 2'd0;
          case (ir[3:0])
            4'h1: begin a <= mval; z <= (mval == 0); end
            4'h2: begin a <= opr; z <= (opr == 0); end
            4'h3: mem[opr] <= a;
            4'h4, 4'h5, 4'h6, 4'h7, 4'h8, 4'h9: begin a <= y; z <= alu_z; c <= alu_c; end
            4'hD: out_port <= a;
            4'hE: begin a <= in_port; z <= (in_port == 0); end
            4'hF: halted <= 1'b1;
            default: ;
          endcase
        end
      endcase
    end
  end
endmodule]],
}

-- dependencies so a referenced module pulls in what it instantiates
Lib.Deps = { ohm8_cpu = { "ohm8_alu", "ohm8_pc" } }

-- Returns library source for every ohm_* module referenced by `src` (and their dependencies).
function Lib.ResolveFor(src: string): string
	local need, order = {}, {}
	local function add(name)
		if need[name] or not Lib.Modules[name] then return end
		need[name] = true
		for _, d in ipairs(Lib.Deps[name] or {}) do
			add(d)
		end
		table.insert(order, name)
	end
	for word in string.gmatch(src, "[%a_][%w_]*") do
		if Lib.Modules[word] then
			-- skip if the user defines a module with the same name
			if not string.find(src, "module%s+" .. word .. "[%s%(#;]") then add(word) end
		end
	end
	local parts = {}
	for _, n in ipairs(order) do
		table.insert(parts, Lib.Modules[n])
	end
	return table.concat(parts, "\n")
end

return Lib
