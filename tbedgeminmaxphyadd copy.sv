//------------------------------------------------------------
// Created by : Shashank Chakilam (schakilam@sfsu.edu)
// SystemVerilog OOP Testbench for nf2_mdio (non-UVM)
// with simplified coverage in scoreboard, summary, register map, PHY‐select, write‐data and read‐data
// and corner cases for min/max/phy/add cases.
//------------------------------------------------------------

`timescale 1ns/1ps

`ifndef MDIO_REG_ADDR_WIDTH
  `define MDIO_REG_ADDR_WIDTH 7
`endif
`ifndef CPCI_NF2_DATA_WIDTH
  `define CPCI_NF2_DATA_WIDTH 32
`endif

//------------------------------------------------------------------------------
// 1. Interface
//------------------------------------------------------------------------------
interface mdio_if(
    input logic clk,
    input logic reset
);
    // Register-level signals
    logic [`MDIO_REG_ADDR_WIDTH-1:0] phy_reg_addr;
    logic [`CPCI_NF2_DATA_WIDTH-1:0] phy_reg_wr_data;
    logic                            phy_reg_req;
    logic                            phy_reg_rd_wr_L;
    logic                            phy_reg_ack;
    logic [`CPCI_NF2_DATA_WIDTH-1:0] phy_reg_rd_data;

    // MDIO physical line
    logic  phy_mdc;
    tri1   phy_mdio;
    logic  phy_mdata_out;
    logic  phy_mdata_tri;
    logic  phy_mdata_in;

    // Tri-state connection
    assign phy_mdio    = phy_mdata_tri ? phy_mdata_out : 1'bz;
    assign phy_mdata_in = phy_mdio;

    // Modports
    modport drv_mp(
        input  clk, reset, phy_mdc,
        output phy_reg_req, phy_reg_rd_wr_L,
               phy_reg_addr, phy_reg_wr_data,
        input  phy_reg_ack, phy_reg_rd_data
    );
    modport mon_mp(
        input  clk, reset, phy_mdc,
        input  phy_reg_req, phy_reg_rd_wr_L,
               phy_reg_addr, phy_reg_wr_data,
        input  phy_reg_ack, phy_reg_rd_data
    );
endinterface

//------------------------------------------------------------------------------
// 2. Transaction Class
//------------------------------------------------------------------------------
class mdio_transaction;
    rand bit          read;
    rand bit [1:0]    phy_sel;
    rand bit [4:0]    phy_addr;
    rand bit [15:0]   write_data;
    bit [15:0]        read_data;

    bit               force_invalid_phy = 0;  // New: Force invalid PHY
    bit               force_invalid_addr = 0; // New: Force invalid address
  	
  	// Constraints
    //constraint addr_range { phy_addr   < 10; }
   // constraint sel_range  { phy_sel    < 4;  }
    constraint data_range { write_data < 65536; }
  
  	// Constraints
    constraint valid_addr {
        if (!force_invalid_phy) {
            phy_sel inside {[0:3]};
        } else {
            phy_sel inside {[4:$]};
        }
        
        if (!force_invalid_addr) {
            phy_addr inside {[0:31]}; // Assuming 32 registers max
        } else {
            phy_addr inside {[32:$]};
        }
    }

    // Pack into 32-bit MDIO command
    function logic [31:0] pack_cmd();
        return { read ? 1'b0 : 1'b1,
                 1'b0,
                 phy_sel,
                 3'b0,
                 phy_addr,
                 write_data };
    endfunction

    // Human-readable string
    function string to_string();
        return $sformatf("[%s SEL=%0d ADDR=%0d DATA=0x%0h]",
                         read ? "READ" : "WRITE",
                         phy_sel, phy_addr, write_data);
    endfunction
endclass

//------------------------------------------------------------------------------
// 3. Generator
//------------------------------------------------------------------------------
class mdio_generator;
    mailbox gen_mb;
    int     gen_count;

    function new(mailbox mb);
        gen_mb    = mb;
        gen_count = 0;
    endfunction

    task gen_trans(int n);
        mdio_transaction tr;
        repeat (n) begin
            tr = new();
            assert(tr.randomize());
            gen_count++;
            $display("TIME=%0t GENERATOR[%0d]: %s",
                     $time, gen_count, tr.to_string());
            gen_mb.put(tr);
            #($urandom_range(20,50));
        end
    endtask
  task gen_edge_cases();
    mdio_transaction tr;
    
    // Test all PHYs and first few addresses
    for (int phy = 0; phy < 4; phy++) begin
        for (int addr = 0; addr < 4; addr++) begin
            // MIN value (0x0000)
            tr = new();
            tr.read = 0; // Write
            tr.phy_sel = phy;
            tr.phy_addr = addr;
            tr.write_data = 16'h0000;
            gen_mb.put(tr);
            $display("TIME=%0t EDGE_CASE: PHY%0d ADDR%0d WRITE_MIN=0x%0h", 
                    $time, phy, addr, tr.write_data);
            #($urandom_range(20,50));
            
            // MAX value (0xFFFF)
            tr = new();
            tr.read = 0; // Write
            tr.phy_sel = phy;
            tr.phy_addr = addr;
            tr.write_data = 16'hFFFF;
            gen_mb.put(tr);
            $display("TIME=%0t EDGE_CASE: PHY%0d ADDR%0d WRITE_MAX=0x%0h", 
                    $time, phy, addr, tr.write_data);
            #($urandom_range(20,50));
            
            // Read back
            tr = new();
            tr.read = 1; // Read
            tr.phy_sel = phy;
            tr.phy_addr = addr;
            gen_mb.put(tr);
            $display("TIME=%0t EDGE_CASE: PHY%0d ADDR%0d READ_BACK", 
                    $time, phy, addr);
            #($urandom_range(20,50));
        end
    end
	endtask
  task gen_invalid_address_tests();
        mdio_transaction tr;
        
        // Test invalid PHY addresses
        repeat (5) begin
            tr = new();
            assert(tr.randomize() with {
                force_invalid_phy == 1;
                phy_sel dist {4:=1, 5:=1, [6:15]:/1};
            });
            $display("TIME=%0t INVALID_TEST: Invalid PHY=%0d", $time, tr.phy_sel);
            gen_mb.put(tr);
            #($urandom_range(20,50));
        end

        // Test invalid register addresses
        repeat (5) begin
            tr = new();
            assert(tr.randomize() with {
                force_invalid_addr == 1;
                phy_addr dist {32:=1, 33:=1, [34:63]:/1};
            });
            $display("TIME=%0t INVALID_TEST: Invalid ADDR=%0d", $time, tr.phy_addr);
            gen_mb.put(tr);
            #($urandom_range(20,50));
        end

        // Test both invalid
        repeat (3) begin
            tr = new();
            assert(tr.randomize() with {
                force_invalid_phy == 1;
                force_invalid_addr == 1;
            });
            $display("TIME=%0t INVALID_TEST: Invalid PHY=%0d ADDR=%0d", 
                     $time, tr.phy_sel, tr.phy_addr);
            gen_mb.put(tr);
            #($urandom_range(20,50));
        end
    endtask
endclass

//------------------------------------------------------------------------------
// 4. Driver
//------------------------------------------------------------------------------
class mdio_driver;
    mailbox            gen_mb, drv_mb;
    virtual mdio_if.drv_mp vif;
    int                drv_count;

    function new(mailbox gb, mailbox db, virtual mdio_if.drv_mp v);
        gen_mb    = gb;
        drv_mb    = db;
        vif       = v;
        drv_count = 0;
    endfunction

    task drive();
        mdio_transaction tr;
        logic [31:0]     cmd;
        forever begin
            gen_mb.get(tr);
            drv_count++;
            cmd = tr.pack_cmd();
          
          	// Skip preamble for invalid addresses to save time
            if (tr.phy_sel <= 3 && tr.phy_addr <= 31) begin
                // send 32-bit preamble only for valid addresses
                repeat (32) @(posedge vif.phy_mdc);
            end
          
            // send 32-bit preamble
            //repeat (32) @(posedge vif.phy_mdc);

            // issue register request
            vif.phy_reg_req     <= 1;
            vif.phy_reg_rd_wr_L <= tr.read;
            vif.phy_reg_addr    <= {tr.phy_sel, tr.phy_addr};
            vif.phy_reg_wr_data <= cmd[15:0];

            // wait for ack
            @(posedge vif.clk);
            wait (vif.phy_reg_ack);
            @(posedge vif.clk);

            // capture read data
            if (tr.read)
                tr.read_data = vif.phy_reg_rd_data[15:0];

            // complete transaction
            vif.phy_reg_req <= 0;
            drv_mb.put(tr);
            $display("TIME=%0t DRIVER[%0d]: Data=0x%0h",
                     $time, drv_count, tr.read_data);
            @(posedge vif.clk);
        end
    endtask
endclass

//------------------------------------------------------------------------------
// 5. Monitor
//------------------------------------------------------------------------------
class mdio_monitor;
    mailbox               drv_mb, mon_mb;
    virtual mdio_if.mon_mp vif;
    int                   mon_count;

    function new(mailbox db, mailbox mb, virtual mdio_if.mon_mp v);
        drv_mb    = db;
        mon_mb    = mb;
        vif       = v;
        mon_count = 0;
    endfunction

    task monitor();
        mdio_transaction tr;
        bit prev_req = 0;
        forever begin
            @(posedge vif.clk);
            // on request edge, snapshot command
            if (vif.phy_reg_req && !prev_req) begin
                tr = new();
                tr.read       = vif.phy_reg_rd_wr_L;
                tr.phy_sel    = vif.phy_reg_addr[6:5];
                tr.phy_addr   = vif.phy_reg_addr[4:0];
                tr.write_data = vif.phy_reg_wr_data[15:0];
            end
            // on ack, forward to scoreboard
            if (vif.phy_reg_ack && vif.phy_reg_req) begin
                mon_count++;
                if (tr.read)
                    tr.read_data = vif.phy_reg_rd_data[15:0];
                mon_mb.put(tr);
                $display("TIME=%0t MONITOR[%0d]: %s => Data=0x%0h",
                         $time, mon_count, tr.to_string(), tr.read_data);
            end
            prev_req = vif.phy_reg_req;
        end
    endtask
endclass

//------------------------------------------------------------------------------
// 6. Scoreboard + Simplified Coverage
//------------------------------------------------------------------------------
class mdio_scoreboard;
    mailbox                    mon_mb;
    bit [15:0]                 storage[string];
    int                        sb_count;
    int                        write_count;
    int                        read_ok_count;
    int                        warn_count;
	int read_before_write = 0;
	int data_mismatch = 0;
    // covergroup inside class, explicit sampling
    covergroup sb_cov;
        cp_op:    coverpoint sb_tr.read      { bins write_op={0}; bins read_op={1}; }
        cp_sel:   coverpoint sb_tr.phy_sel   {
                       bins phy0={0}; bins phy1={1};
                       bins phy2={2}; bins phy3={3};
                   }
        cp_addr:  coverpoint sb_tr.phy_addr  {
                       bins a0={0}; bins a1={1}; bins a2={2}; bins a3={3};
                       bins a4={4}; bins a5={5}; bins a6={6}; bins a7={7};
                       bins a8={8}; bins a9={9}; 
                   }
        cp_data_w:coverpoint sb_tr.write_data iff (!sb_tr.read) {
                       bins min_data  = {16'h0000};
    				   bins max_data  = {16'hFFFF};
          			   bins small_data  = {[16'h0001:16'h00FF]};
                       bins medium_data = {[16'h0100:16'h0FFF]};
                       bins large_data  = {[16'h1000:16'hFFFF]};
                   }
      cp_data_r:coverpoint sb_tr.read_data iff (sb_tr.read);
        cross_op_sel: cross cp_op, cp_sel;
      
      cp_invalid_phy: coverpoint sb_tr.phy_sel {
        bins valid_phys = {[0:3]};
        bins invalid_phys = {[4:$]};
    }
    
    cp_invalid_addr: coverpoint sb_tr.phy_addr {
        bins valid_addrs = {[0:31]};
        bins invalid_addrs = {[32:$]};
    }
    
    cross_invalid: cross cp_invalid_phy, cp_invalid_addr;
    endgroup

    mdio_transaction sb_tr;  // temp transaction handle

    function new(mailbox mb);
        mon_mb        = mb;
        sb_count      = 0;
        write_count   = 0;
        read_ok_count = 0;
        warn_count    = 0;
        sb_cov        = new();  // create coverage instance
    endfunction

    task check();
        string key;
        forever begin
            mon_mb.get(sb_tr);
            sb_count++;
            sb_cov.sample();       // sample all coverpoints
          
          	// Skip coverage sampling for invalid addresses
            if (sb_tr.phy_sel > 3 || sb_tr.phy_addr > 31) begin
                $display("TIME=%0t SB INVALID_ADDR: PHY=%0d ADDR=%0d %s",
                         $time, sb_tr.phy_sel, sb_tr.phy_addr,
                         sb_tr.read ? "READ" : "WRITE");
                continue;
            end
          
            key = $sformatf("%0d_%0d", sb_tr.phy_sel, sb_tr.phy_addr);
          	
          	if (!sb_tr.read && (sb_tr.write_data == 16'h0000 || sb_tr.write_data == 16'hFFFF))
    $display("EDGE CASE VERIFIED: %s", sb_tr.to_string());

            if (!sb_tr.read) begin
                // write
                storage[key]  = sb_tr.write_data;
                write_count++;
                $display("TIME=%0t SB WRITE[%0d]: %s=0x%0h",
                         $time, sb_count, key, sb_tr.write_data);
            end else begin
                // read
                if (!storage.exists(key)) begin
                  warn_count++;
                  read_before_write++;
                    $display("TIME=%0t SB WARN [%0d]: Read-before-write %s",
                             $time, sb_count, key);
                end else if (storage[key] !== sb_tr.read_data) begin
                  warn_count++;
                  data_mismatch++;
                    $display("TIME=%0t SB ERROR[%0d]: Mismatch %s exp=0x%0h got=0x%0h",$time, sb_count, key, storage[key], sb_tr.read_data);
                end else begin
                    read_ok_count++;
                    $display("TIME=%0t SB READOK[%0d]: %s=0x%0h",
                             $time, sb_count, key, sb_tr.read_data);
                end
            end
        end
    endtask
endclass

//------------------------------------------------------------------------------
// 7. Top-Level Testbench
//------------------------------------------------------------------------------
module tb;
    logic clk, reset;
    integer phy_idx, reg_idx;
    string  key;

    // clock & reset
    initial begin clk = 0;  forever #5 clk = ~clk; end
    initial begin reset = 1; #20 reset = 0; end

    // interface & DUT
    mdio_if      mdio_if(.clk(clk), .reset(reset));
    nf2_mdio     dut (
        .phy_reg_req    (mdio_if.phy_reg_req),
        .phy_reg_rd_wr_L(mdio_if.phy_reg_rd_wr_L),
        .phy_reg_ack    (mdio_if.phy_reg_ack),
        .phy_reg_addr   (mdio_if.phy_reg_addr),
        .phy_reg_rd_data(mdio_if.phy_reg_rd_data),
        .phy_reg_wr_data(mdio_if.phy_reg_wr_data),
        .phy_mdc        (mdio_if.phy_mdc),
        .phy_mdata_out  (mdio_if.phy_mdata_out),
        .phy_mdata_tri  (mdio_if.phy_mdata_tri),
        .phy_mdata_in   (mdio_if.phy_mdata_in),
        .reset          (reset),
        .clk            (clk)
    );
    phy_mdio_port phy(
        .mdc  (mdio_if.phy_mdc),
        .mdio (mdio_if.phy_mdio)
    );

    // mailboxes & agents
    mailbox         gen_mb = new();
    mailbox         drv_mb = new();
    mailbox         mon_mb = new();
    mdio_generator  gen    = new(gen_mb);
    mdio_driver     drv    = new(gen_mb, drv_mb, mdio_if);
    mdio_monitor    mon    = new(drv_mb, mon_mb, mdio_if);
    mdio_scoreboard sb     = new(mon_mb);

    initial begin
        // fire off all agents
        fork
          gen.gen_trans(600);				// Random transactions
          gen.gen_edge_cases();				// Edge case transactions
          gen.gen_invalid_address_tests(); // Invalid address tests
            drv.drive();
            mon.monitor();
            sb.check();
        join_none

        // wait for completion
      wait (gen.gen_count == 600);
        wait (sb.sb_count >= (600 + 13 + 4*4*3));
        #100;

        // summary
        $display("\n==== SUMMARY ====");
        $display("Generated  : %0d", gen.gen_count);
        $display("Observed   : %0d", sb.sb_count);
        $display("Writes OK  : %0d", sb.write_count);
        $display("Reads OK   : %0d", sb.read_ok_count);
        $display("Warnings   : %0d", sb.warn_count);

   //////   
		$display("\n==== DETAILED WARNING ANALYSIS ====");
      	$display("Read-before-write cases: %0d", sb.read_before_write);
      	$display("Data mismatch cases    : %0d", sb.data_mismatch);
		$display("Unwritten registers    :");
		foreach (sb.storage[i]) begin
    		if (sb.storage[i] === 'hx) begin
        		$display("  %s", i);
   			 end
		end   
   /////
        // register map dump
        $display("\n==== REGISTER MAP ====");
        for (phy_idx = 0; phy_idx < 4; phy_idx++) begin
            $write("PHY%0d:", phy_idx);
            for (reg_idx = 0; reg_idx < 10; reg_idx++) begin
                key = $sformatf("%0d_%0d", phy_idx, reg_idx);
                if (sb.storage.exists(key))
                    $write(" %0h", sb.storage[key]);
                //else
                   // $write(" ----");
            end
            $display("");
        end

        // coverage report
        $display("\n==== COVERAGE ====");
        $display("Op Type     : %0.1f%%", sb.sb_cov.cp_op.get_coverage());
        $display("PHY Select  : %0.1f%%", sb.sb_cov.cp_sel.get_coverage());
        $display("Address     : %0.1f%%", sb.sb_cov.cp_addr.get_coverage());
        $display("Write-Data  : %0.1f%%", sb.sb_cov.cp_data_w.get_coverage());
        $display("Read-Data   : %0.1f%%", sb.sb_cov.cp_data_r.get_coverage());
        $display("Op×PHY Cross: %0.1f%%", sb.sb_cov.cross_op_sel.get_coverage());

        $finish;
    end
  
  initial begin
    //$vcdpluson();
    $dumpfile("dump.vcd");
    $dumpvars;
  end
endmodule
