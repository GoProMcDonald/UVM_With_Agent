`include "uvm_macros.svh"

package my_pkg;

  import uvm_pkg::*;

  // -------------------------------------------------
  // 1. 寄存器/事务/adapter/sequence等原有部分（完全保留）
  // -------------------------------------------------

  class my_reg extends uvm_reg;
    `uvm_object_utils(my_reg)
    rand uvm_reg_field f1;
    function new (string name = "");
      super.new(name, 8, UVM_NO_COVERAGE);
    endfunction
    function void build;
      f1 = uvm_reg_field::type_id::create("f1");
      f1.configure(this, 8, 0, "RW", 0, 0, 1, 1, 0);
    endfunction
  endclass

  class my_reg_model extends uvm_reg_block;
    `uvm_object_utils(my_reg_model)
    rand my_reg r0;
    rand my_reg r1;
    function new (string name = "");
      super.new(name, build_coverage(UVM_NO_COVERAGE));
    endfunction
    function void build;
      r0 = my_reg::type_id::create("r0");
      r0.build();
      r0.configure(this);
      r0.add_hdl_path_slice("r0", 0, 8);
      r1 = my_reg::type_id::create("r1");
      r1.build();
      r1.configure(this);
      r1.add_hdl_path_slice("r1", 0, 8);
      default_map = create_map("my_map", 0, 2, UVM_LITTLE_ENDIAN);
      default_map.add_reg(r0, 0, "RW");
      default_map.add_reg(r1, 1, "RW");
      lock_model();
    endfunction
  endclass

  class my_transaction extends uvm_sequence_item;
    `uvm_object_utils(my_transaction)
    rand bit cmd;
    rand int addr;
    rand int data;
    constraint c_addr { addr >= 0; addr < 256; }
    constraint c_data { data >= 0; data < 256; }
    function new (string name = "");
      super.new(name);
    endfunction
    function string convert2string;
      return $sformatf("cmd=%b, addr=%0d, data=%0d", cmd, addr, data);
    endfunction
    function void do_copy(uvm_object rhs);
      my_transaction tx;
      $cast(tx, rhs);
      cmd  = tx.cmd;
      addr = tx.addr;
      data = tx.data;
    endfunction
    function bit do_compare(uvm_object rhs, uvm_comparer comparer);
      my_transaction tx;
      bit status = 1;
      $cast(tx, rhs);
      status &= (cmd  == tx.cmd);
      status &= (addr == tx.addr);
      status &= (data == tx.data);
      return status;
    endfunction
  endclass

  class my_adapter extends uvm_reg_adapter;
    `uvm_object_utils(my_adapter)
    function new (string name = "");
      super.new(name);
    endfunction
    function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
      my_transaction tx;
      tx = my_transaction::type_id::create("tx");
      tx.cmd = (rw.kind == UVM_WRITE);
      tx.addr = rw.addr;
      if (tx.cmd)
        tx.data = rw.data;
      return tx;
    endfunction
    function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
      my_transaction tx;
      assert( $cast(tx, bus_item) )
        else `uvm_fatal("", "A bad thing has just happened in my_adapter")
      if (tx.addr < 2)
      begin
        rw.kind = tx.cmd ? UVM_WRITE : UVM_READ;
        rw.addr = tx.addr;
        rw.data = tx.data;
        rw.status = UVM_IS_OK;
      end
      else
        rw.status = UVM_NOT_OK;
    endfunction
  endclass

  class my_reg_seq extends uvm_sequence;
    `uvm_object_utils(my_reg_seq)
    function new (string name = "");
      super.new(name);
    endfunction
    my_reg_model regmodel;
    task body;
      uvm_status_e   status;
      uvm_reg_data_t incoming;
      if (starting_phase != null)
        starting_phase.raise_objection(this);
      regmodel.r0.write(status, .value(111), .parent(this));
      assert( status == UVM_IS_OK );
      regmodel.r1.write(status, .value(222), .parent(this));
      assert( status == UVM_IS_OK );
      regmodel.r0.read(status, .value(incoming), .parent(this));
      assert( status == UVM_IS_OK );
      assert( incoming == 111 )
        else `uvm_warning("", $sformatf("incoming = %4h, expected = 111", incoming))
      regmodel.r1.read(status, .value(incoming), .parent(this));
      assert( status == UVM_IS_OK );
      assert( incoming == 222 )
        else `uvm_warning("", $sformatf("incoming = %4h, expected = 222", incoming))
      if (starting_phase != null)
        starting_phase.drop_objection(this);
    endtask
  endclass

  // -------------------------------------------------
  // 2. sequencer类型定义
  // -------------------------------------------------
  typedef uvm_sequencer #(my_transaction) my_sequencer;

  // -------------------------------------------------
  // 3. driver/monitor/scoreboard 完全照搬
  // -------------------------------------------------

  class my_driver extends uvm_driver #(my_transaction);
    `uvm_component_utils(my_driver)
    virtual dut_if dut_vi;
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function void build_phase(uvm_phase phase);
      if( !uvm_config_db #(virtual dut_if)::get(this, "", "dut_if", dut_vi) )
        `uvm_error("", "uvm_config_db::get failed")
    endfunction
    task run_phase(uvm_phase phase);
      forever begin
        seq_item_port.get_next_item(req);
        dut_vi.en    <= 1;
        dut_vi.cmd   <= req.cmd;
        dut_vi.addr  <= req.addr;
        if (req.cmd)
          dut_vi.wdata <= req.data;
        @(posedge dut_vi.clock);
        if (req.cmd == 0) begin
          @(posedge dut_vi.clock);
          req.data = dut_vi.rdata;
        end
        seq_item_port.item_done();
      end
    endtask
  endclass

  class my_monitor extends uvm_monitor;
    `uvm_component_utils(my_monitor)
    virtual dut_if vif;
    my_transaction trans;
    uvm_analysis_port #(my_transaction) ap;
    covergroup reg_cov;
      coverpoint vif.cmd {
        bins read  = {0};
        bins write = {1};
      }
      coverpoint vif.addr {
        bins addr_bins[] = {[0:1]};
      }
      coverpoint vif.wdata {
        bins low  = {[0:127]};
        bins high = {[128:255]};
      }
      cross vif.cmd, vif.addr;
    endgroup
    function new(string name, uvm_component parent);
      super.new(name, parent);
      ap = new("ap", this);
      reg_cov = new();
    endfunction
    function void build_phase(uvm_phase phase);
      if (!uvm_config_db #(virtual dut_if)::get(this, "", "dut_if", vif)) begin
        `uvm_fatal("MON", "Failed to get virtual interface from config DB")
      end
    endfunction
    task run_phase(uvm_phase phase);
      forever begin
        @(posedge vif.clock);
        if (vif.en) begin
          trans = my_transaction::type_id::create("trans", this);
          trans.cmd  = vif.cmd;
          trans.addr = vif.addr;
          trans.data = vif.cmd ? vif.wdata : vif.rdata;
          reg_cov.sample();
          ap.write(trans);
          `uvm_info("MON", $sformatf("MON captured: %s", trans.convert2string()), UVM_LOW)
        end
      end
    endtask
  endclass

  class my_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(my_scoreboard)
    uvm_analysis_imp #(my_transaction, my_scoreboard) analysis_export;
    function new(string name, uvm_component parent);
      super.new(name, parent);
      analysis_export = new("analysis_export", this);
    endfunction
    function void write(my_transaction t);
      `uvm_info("SCOREBOARD", $sformatf("收到: cmd=%0d addr=%0d data=%0d", t.cmd, t.addr, t.data), UVM_LOW)
      if (t.cmd && t.addr == 0 && t.data != 111)
        `uvm_error("SCOREBOARD", $sformatf("r0写入数据不符，期望=111，实际=%0d", t.data))
      else if (t.cmd && t.addr == 1 && t.data != 222)
        `uvm_error("SCOREBOARD", $sformatf("r1写入数据不符，期望=222，实际=%0d", t.data))
      else if (t.cmd)
        `uvm_info("SCOREBOARD", "写入正确", UVM_LOW)
    endfunction
  endclass

  // -------------------------------------------------
  // 4. agent结构（新加）
  // -------------------------------------------------
  class my_agent extends uvm_agent;
    `uvm_component_utils(my_agent)
    my_driver    m_driv;
    my_monitor   m_mon;
    my_sequencer m_seqr;
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function void build_phase(uvm_phase phase);
      m_seqr = my_sequencer::type_id::create("m_seqr", this);
      m_driv = my_driver   ::type_id::create("m_driv", this);
      m_mon  = my_monitor  ::type_id::create("m_mon",  this);
    endfunction
    function void connect_phase(uvm_phase phase);
      m_driv.seq_item_port.connect(m_seqr.seq_item_export);
    endfunction
  endclass

  // -------------------------------------------------
  // 5. env结构，使用agent
  // -------------------------------------------------
  class my_env extends uvm_env;
    `uvm_component_utils(my_env)
    my_agent      m_agent;
    my_scoreboard m_scb;
    my_reg_model  regmodel;
    my_adapter    m_adapter;
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function void build_phase(uvm_phase phase);
      m_agent   = my_agent::type_id::create("m_agent", this);
      m_scb     = my_scoreboard::type_id::create("m_scb", this);
      regmodel  = my_reg_model::type_id::create("regmodel", this);
      regmodel.build();
      m_adapter = my_adapter::type_id::create("m_adapter", this);
    endfunction
    function void connect_phase(uvm_phase phase);
      regmodel.default_map.set_sequencer(.sequencer(m_agent.m_seqr), .adapter(m_adapter));
      regmodel.default_map.set_base_addr(0);
      regmodel.add_hdl_path("top.dut1");
      m_agent.m_mon.ap.connect(m_scb.analysis_export);
    endfunction
  endclass

  // -------------------------------------------------
  // 6. test类（调用env即可）
  // -------------------------------------------------
  class my_test extends uvm_test;
    `uvm_component_utils(my_test)
    my_env m_env;
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function void build_phase(uvm_phase phase);
      m_env = my_env::type_id::create("m_env", this);
    endfunction
    task run_phase(uvm_phase phase);
      my_reg_seq seq;
      seq = my_reg_seq::type_id::create("seq");
      if ( !seq.randomize() )
        `uvm_error("", "Randomize failed")
      seq.regmodel = m_env.regmodel;
      seq.starting_phase = phase;
      seq.start( m_env.m_agent.m_seqr ); // agent结构
    endtask
  endclass

endpackage : my_pkg

module top;

  import uvm_pkg::*;// 导入 UVM 包
  import my_pkg::*;// 导入自定义包 my_pkg
  
  dut_if dut_if1 ();// 创建一个 DUT 接口实例 dut_if1
  
  dut    dut1 ( .dif(dut_if1) );// 创建一个 DUT 实例 dut1，并将 dut_if1 连接到它的 dif 接口。.dif（点dif）其实就是DUT模块端口名的简写

  // Clock generator
  initial
  begin
    dut_if1.clock = 0;// 初始化时钟信号为 0
    forever #5 dut_if1.clock = ~dut_if1.clock;
  end
  initial begin
    $dumpfile("dump.vcd"); // 指定VCD文件名
    $dumpvars(0, top);     // 记录顶层模块所有信号（假设顶层模块叫top）
end

  initial
  begin
    uvm_config_db #(virtual dut_if)::set(null, "*", "dut_if", dut_if1);// 让所有UVM组件都能通过" dut_if "这个名字拿到虚拟接口dut_if1，以便后续驱动和监控DUT信号。
    
    uvm_top.finish_on_completion = 1;// 设置 UVM 顶层的 finish_on_completion 为 1，表示测试完成后自动结束仿真
    
    run_test("my_test");// 启动测试，传入测试类 my_test 的名称。my_test 是我们之前定义的测试类，它会创建环境、寄存器模型和序列等。
  end

endmodule: top