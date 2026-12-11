// 
// c1541_track
// Copyright (c) 2016 Sorgelig
//
// This source file is free software: you can redistribute it and/or modify
// it under the terms of the Lesser GNU General Public License as published
// by the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This source file is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <http://www.gnu.org/licenses/>.
//
//
/////////////////////////////////////////////////////////////////////////

module c1541_track
(
	input         clk,
	input         reset,
	
	input         gcr_mode,

	output [31:0] sd_lba,
	output  [5:0] sd_blk_cnt,
	output reg    sd_rd,
	output reg    sd_wr,
	input         sd_ack,

	input         save_track,
	input         change,
	input   [6:0] track,
	output reg    busy
);

assign sd_lba     = lba;
assign sd_blk_cnt = gcr_mode ? 6'h1F : len[5:0];

wire [6:0] track_s;
wire       change_s, save_track_s, reset_s;

iecdrv_sync #(7) track_sync  (clk, track,      track_s);
iecdrv_sync #(1) change_sync (clk, change,     change_s);
iecdrv_sync #(1) save_sync   (clk, save_track, save_track_s);
iecdrv_sync #(1) reset_sync  (clk, reset,      reset_s);

localparam [409:0] START_SECTORS = {
	10'd0, 10'd21, 10'd42, 10'd63, 10'd84, 10'd105, 10'd126, 10'd147,
	10'd168, 10'd189, 10'd210, 10'd231, 10'd252, 10'd273, 10'd294, 10'd315,
	10'd336, 10'd357, 10'd376, 10'd395, 10'd414, 10'd433, 10'd452, 10'd471,
	10'd490, 10'd508, 10'd526, 10'd544, 10'd562, 10'd580, 10'd598, 10'd615,
	10'd632, 10'd649, 10'd666, 10'd683, 10'd700, 10'd717, 10'd734, 10'd751,
	10'd768
};

function [9:0] start_sector(input [6:0] cylinder);
	start_sector = START_SECTORS[409 - 10*cylinder -: 10];
endfunction

function [9:0] sector_count_minus_one(input [6:0] cylinder);
	sector_count_minus_one = start_sector(cylinder + 1'b1) - start_sector(cylinder) - 1'b1;
endfunction

reg [31:0] lba;
reg  [9:0] len;

always @(posedge clk) begin
	reg  [6:0] cur_track = 0;
	reg  [6:0] track_new;
	reg        old_change, update = 0;
	reg        saving = 0, initing = 0;
	reg        old_save_track = 0;
	reg        old_ack;

	// delay track change after sync, so make sure save_track comes first.
	// G64 addresses half-tracks. D64 has 40 indexed tracks in the table.
	// Use a sentinel for positions beyond the represented disk geometry.
	track_new <= gcr_mode ? (track_s < 84 ? track_s : 7'h7f) :
	                       (track_s < 80 ? {1'b0, track_s[6:1]} : 7'h7f);

	old_change <= change_s;
	if(~old_change & change_s) update <= 1;
	
	old_ack <= sd_ack;
	if(sd_ack) {sd_rd,sd_wr} <= 0;

	if(reset_s) begin
		cur_track <= '1;
		busy      <= 0;
		sd_rd     <= 0;
		sd_wr     <= 0;
		saving    <= 0;
		initing   <= 0;
		update    <= 1;
	end
	else if(busy) begin
		if(old_ack && ~sd_ack) begin
			saving  <= 0;
			initing <= 0;
			if((initing || saving) && (cur_track != track_new) && track_new != 7'h7f) begin
				cur_track <= track_new;
				len       <= gcr_mode ? 10'd0 : sector_count_minus_one(track_new);
				lba       <= gcr_mode ? track_new : start_sector(track_new);
				sd_rd     <= 1;
			end
			else begin
				busy      <= 0;
			end
		end
	end
	else begin
		old_save_track <= save_track_s;
		if((old_save_track ^ save_track_s) && cur_track != 7'h7f) begin
			saving    <= 1;
			len       <= gcr_mode ? 10'd0 : sector_count_minus_one(cur_track);
			lba       <= gcr_mode ? cur_track : start_sector(cur_track);
			sd_wr     <= 1;
			busy      <= 1;
		end
		else if(update & ~gcr_mode) begin
			update    <= 0;
			initing   <= 1;
			cur_track <= 17;
			len       <= gcr_mode ? 10'd0 : sector_count_minus_one(17);
			lba       <= start_sector(17);
			sd_rd     <= 1;
			busy      <= 1;
		end
		else if(track_new == 7'h7f) begin
			cur_track <= 7'h7f;
		end
		else if(cur_track != track_new || (update & gcr_mode)) begin
			cur_track <= track_new;
			len       <= gcr_mode ? 10'd0 : sector_count_minus_one(track_new);
			lba       <= gcr_mode ? track_new : start_sector(track_new);
			sd_rd     <= 1;
			busy      <= 1;
			update    <= 0;
		end
	end
end

endmodule
