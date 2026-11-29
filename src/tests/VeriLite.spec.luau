return function(OW)
	local VL = require(OW.Languages.VeriLite)

	return {
		["4-bit counter counts and wraps"] = function(t)
			local sim, _, errs = VL.Compile([[
module counter(input clk, input rst, output reg [3:0] q);
  always @(posedge clk) begin
    if (rst) q <= 4'd0;
    else q <= q + 1;
  end
endmodule
]])
			t.ok(sim, errs and errs[1].msg)
			sim:Set("rst", 1)
			sim:Clock("clk", 1)
			sim:Set("rst", 0)
			sim:Clock("clk", 5)
			t.eq(sim:Get("q"), 5)
			sim:Clock("clk", 11)
			t.eq(sim:Get("q"), 0, "wraps at 16")
		end,
		["full adder via concat carry"] = function(t)
			local sim, _, errs = VL.Compile([[
module add4(input [3:0] a, input [3:0] b, output [3:0] s, output c);
  assign {c, s} = a + b;
endmodule
]])
			t.ok(sim, errs and errs[1].msg)
			sim:Set("a", 9)
			sim:Set("b", 8)
			sim:Advance(1)
			t.eq(sim:Get("s"), 1)
			t.eq(sim:Get("c"), 1)
		end,
		["hierarchy, parameters and case"] = function(t)
			local sim, _, errs = VL.Compile(
				[[
module dec7(input [3:0] d, output reg [6:0] seg);
  always @(*) begin
    case (d)
      4'd0: seg = 7'b0111111;
      4'd1: seg = 7'b0000110;
      default: seg = 7'b1000000;
    endcase
  end
endmodule
module divider #(parameter N = 4) (input clk, output reg tick);
  reg [7:0] c;
  always @(posedge clk) begin
    if (c == N - 1) begin c <= 0; tick <= 1; end
    else begin c <= c + 1; tick <= 0; end
  end
endmodule
module top(input clk, input [3:0] sw, output [6:0] seg, output t);
  dec7 u_dec(.d(sw), .seg(seg));
  divider #(.N(3)) u_div(.clk(clk), .tick(t));
endmodule
]],
				"top"
			)
			t.ok(sim, errs and errs[1].msg)
			sim:Set("sw", 1)
			sim:Advance(1)
			t.eq(sim:Get("seg"), 6, "decoder")
			local ticks = 0
			for _ = 1, 9 do
				sim:Clock("clk", 1)
				if sim:Get("t") == 1 then
					ticks += 1
				end
			end
			t.eq(ticks, 3, "divide by 3")
		end,
		["testbench with delays and display"] = function(t)
			local sim, _, errs = VL.Compile([[
module tb;
  reg clk;
  reg [3:0] n;
  initial begin
    clk = 0; n = 0;
    #50 $display("n=%d", n);
    $finish;
  end
  always #5 clk = ~clk;
  always @(posedge clk) n <= n + 1;
endmodule
]])
			t.ok(sim, errs and errs[1].msg)
			local ok, err = sim:Advance(200)
			t.ok(ok, err and err.msg)
			t.ok(sim.finished, "finished")
			t.ok(#sim.display == 1, "one display line")
			t.ok(string.find(sim.display[1], "n=5", 1, true) ~= nil, sim.display[1])
		end,
		["errors: undeclared and reg driven by assign"] = function(t)
			local _, _, e1 = VL.Compile("module m(output y); assign y = x; endmodule")
			t.ok(e1 and string.find(e1[1].msg, "not declared"), "undeclared")
			local _, _, e2 = VL.Compile("module m(input a, output reg y); assign y = a; endmodule")
			t.ok(e2 and string.find(e2[1].msg, "wire"), "reg by assign")
			local _, _, e3 = VL.Compile("module m(input a, output y); always @(*) y = a; endmodule")
			t.ok(e3 and string.find(e3[1].msg, "reg"), "wire in always")
		end,
		["combinational loop is detected"] = function(t)
			local sim = VL.Compile("module m(output y); wire a; assign a = ~a; assign y = a; endmodule")
			local ok = sim:Advance(1)
			t.ok(not ok, "should fail")
		end,
		["memory read/write and synthesis estimate"] = function(t)
			local sim, design, errs = VL.Compile([[
module ram(input clk, input we, input [3:0] addr, input [7:0] din, output [7:0] dout);
  reg [7:0] mem [0:15];
  assign dout = mem[addr];
  always @(posedge clk) if (we) mem[addr] <= din;
endmodule
]])
			t.ok(sim, errs and errs[1].msg)
			sim:Set("we", 1)
			sim:Set("addr", 3)
			sim:Set("din", 0xAB)
			sim:Clock("clk", 1)
			sim:Set("we", 0)
			sim:Set("addr", 3)
			sim:Advance(1)
			t.eq(sim:Get("dout"), 0xAB)
			local rep = design:Synthesize()
			t.eq(rep.memoryBits, 128, "memory bits")
		end,
	}
end
