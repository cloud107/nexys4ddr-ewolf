module testbench;
reg clk = 0;
always #5 clk = !clk;
wire [3:0] red, green, blue;
wire hs, vs;
top dut(clk, , red, green, blue, hs, vs);
integer x, y, col, row, r, g, b;
reg [11:0] expected;
initial begin
  wait(dut.ready);
  wait(dut.x == 0 && dut.y == 0);
  for (y = 0; y < 525; y = y + 1)
    for (x = 0; x < 800; x = x + 1) begin
      repeat (4) @(posedge clk);
      #1;
      expected = 0;
      if (x < 640 && y >= 40 && y < 440) begin
        col = x / 2;
        row = (y - 40) / 2;
        r = (col >> 5) & 7;
        g = (row >> 5) & 7;
        b = ((col >> 4) ^ (row >> 4)) & 3;
        expected = (r * 2 + (r >> 2)) * 256 + (g * 2 + (g >> 2)) * 16 + b * 5;
        if (col == 0 || col == 319 || row == 0 || row == 199)
          expected = 12'hfff;
      end
      if ({red,green,blue} !== expected || hs !== !(x >= 656 && x < 752) || vs !== !(y >= 490 && y < 492))
        $fatal(1, "Mismatch at %0d,%0d", x, y);
    end
  $display("PASS: 420000 pixels");
  $finish;
end
endmodule
