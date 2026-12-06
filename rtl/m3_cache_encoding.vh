// Cache-maintenance operation encodings shared by both caches and the SoC.
localparam [1:0] M3_MAINT_CLEAN            = 2'b00;
localparam [1:0] M3_MAINT_INVALIDATE       = 2'b01;
localparam [1:0] M3_MAINT_CLEAN_INVALIDATE = 2'b10;
