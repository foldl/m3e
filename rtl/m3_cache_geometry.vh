// Derived geometry for the default two-way, four-word-line cache subsystem.
localparam integer NUM_SETS    = (1 << INDEX_BITS);
localparam integer TOTAL_LINES = (NUM_SETS * 2);
localparam integer TAG_BITS    = (28 - INDEX_BITS);
