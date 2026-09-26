`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 25.09.2026 10:37:33
// Design Name: 
// Module Name: da2_interface
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////

// shift out on rising edge, dac samples on falling edge of sclk (sclk = 25 MHz) (assuming mode 1 SPI)
module da2_interface(
    input clk,
    input rst,
    input [11:0] waveout,    // assuming this can change on the next clock cycle (need to store it somewhere)
    output reg ss,     // also SYNC
    output reg mosi,   // also DIN A
    output reg sclk
    );
    
    localparam IDLE = 2'd0;  // was supposed to use this with en but not going with it
    localparam SS_DELAY = 2'd1;
    localparam TRANS = 2'd2;
    localparam DONE = 2'd3;
    
    reg [1:0] state;
    reg [15:0] saved_wave;  // the whole 16 bit as seen in the datasheet
    
    reg [7:0] clk_div_counter;
    reg [3:0] byte_indexer; // index the 12 bit wave amp
    reg [7:0] multi_purpose_counter;
    
    always @(posedge clk or posedge rst)
    begin
        if(rst)
        begin
            state <= SS_DELAY;
            saved_wave <= 0;
            clk_div_counter <= 0;
            multi_purpose_counter <= 0;
            sclk <= 0;
            ss <= 1;
            mosi <= 0;
            byte_indexer <= 0;
        end
        else
        begin
            case(state)
                SS_DELAY: // 20ns delay
                begin
                    if (multi_purpose_counter == 8'd1)   // delay done, latch waveout and start transferring
                    begin
                        state <= TRANS;
//                        saved_wave[11:0] <= waveout;
                        saved_wave[11:0] <= {~waveout[11], waveout[10:0]};   // two's complement -> offset binary
                        multi_purpose_counter <= 0;
                        byte_indexer <= 15;
                        ss <= 0;
                        
                        // reset stuff 
                        clk_div_counter <= 0;
                        sclk <= 0;
                    end
                    else
                    begin
                        multi_purpose_counter <= multi_purpose_counter + 1;
                    end
                end 
                
                TRANS:
                begin
                    clk_div_counter <= clk_div_counter + 1;
                    
                    if(clk_div_counter == 8'd1)  // 4 clock cycles - 1 sclk clock cycle (toggle every 2nd clock cycle)
                    begin
                        clk_div_counter <= 0;
                        sclk <= ~sclk;
                        multi_purpose_counter <= multi_purpose_counter + 1;
                        
                        if(sclk == 0) // next is 1 (rising edge) (shift out mosi)
                        begin
                            mosi <= saved_wave[byte_indexer]; 
                            byte_indexer <= byte_indexer - 1; 
                        end
                        
                        if (multi_purpose_counter == 31) // two bytes transferred
                        begin
                            state <= DONE;
                            multi_purpose_counter <= 0;
                        end
                    end
                end        
                
                DONE:
                begin
                    state <= SS_DELAY;
                    ss <= 1;
                end        
            endcase
        end
    end
    
    
    
    
endmodule