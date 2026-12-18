// -----------------------------------------------------------------------------
// core_commit_cfg - configuracao do monitor de commit no estagio WB.
// -----------------------------------------------------------------------------
class core_commit_cfg extends uvm_object;
  `uvm_object_utils(core_commit_cfg)

  virtual core_commit_if vif;

  function new(string name = "core_commit_cfg");
    super.new(name);
  endfunction
endclass
