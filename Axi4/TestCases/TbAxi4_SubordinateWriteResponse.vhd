--
--  File Name:         TbAxi4_SubordinateWriteResponse.vhd
--  Design Unit Name:  Architecture of TestCtrl
--  Revision:          OSVVM MODELS STANDARD VERSION
--
--  Maintainer:        Jim Lewis      email:  jim@synthworks.com
--  Contributor(s):
--     Stefan Unrein  stefan.unrein@plc2.de
--
--
--  Description:
--      Write responses sent by the test: AUTO_WRITE_RESPONSE,
--      SendWriteResponse and SendWriteResponseAsync
--
--
--  Developed by:
--        SynthWorks Design Inc.
--        VHDL Training Classes
--        http://www.SynthWorks.com
--
--  Revision History:
--    Date      Version    Description
--
--
--  This file is part of OSVVM.
--
--  Copyright (c) 2026 by SynthWorks Design Inc.
--
--  Licensed under the Apache License, Version 2.0 (the "License");
--  you may not use this file except in compliance with the License.
--  You may obtain a copy of the License at
--
--      https://www.apache.org/licenses/LICENSE-2.0
--
--  Unless required by applicable law or agreed to in writing, software
--  distributed under the License is distributed on an "AS IS" BASIS,
--  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
--  See the License for the specific language governing permissions and
--  limitations under the License.
--

architecture SubordinateWriteResponse of TestCtrl is

  signal TestDone, Sync : integer_barrier := 1 ;

begin

  ------------------------------------------------------------
  -- ControlProc
  --   Set up AlertLog and wait for end of test
  ------------------------------------------------------------
  ControlProc : process
  begin
    -- Initialization of test
    SetTestName("TbAxi4_SubordinateWriteResponse") ;
    SetLogEnable(PASSED, TRUE) ;    -- Enable PASSED logs
    SetLogEnable(INFO, TRUE) ;    -- Enable INFO logs

    -- Wait for testbench initialization
    wait for 0 ns ;  wait for 0 ns ;
    TranscriptOpen ;
    SetTranscriptMirror(TRUE) ;

    -- Wait for Design Reset
    wait until nReset = '1' ;
    ClearAlerts ;

    -- Wait for test to finish
    WaitForBarrier(TestDone, 35 ms) ;

    TranscriptClose ;

    -- One expected ERROR: SendWriteResponse for a write that is not received yet
    EndOfTestReports(ExternalErrors => (FAILURE => 0, ERROR => -1, WARNING => 0), TimeOut => (now >= 35 ms)) ;
    std.env.stop ;
    wait ;
  end process ControlProc ;

  ------------------------------------------------------------
  -- ManagerProc
  --   Generate transactions for AxiManager
  ------------------------------------------------------------
  ManagerProc : process
    variable SendTime : time ;
  begin
    wait until nReset = '1' ;
    WaitForClock(ManagerRec, 2) ;
    SetAxi4Options(ManagerRec, CHECK_BID, TRUE) ;

    log("1. AUTO_WRITE_RESPONSE = TRUE (default): response with GetWrite") ;
    SetAxi4Options(ManagerRec, AWID, 1) ;
    Write(ManagerRec, X"0001_0000", X"0001_0101") ;
    WaitForBarrier(Sync) ;

    log("2. SendWriteResponseAsync before the write is received") ;
    SetAxi4Options(ManagerRec, AWID, 2) ;
    SetAxi4Options(ManagerRec, BRESP, 2) ;      -- expected SLVERR
    WaitForBarrier(Sync) ;                      -- response is queued
    Write(ManagerRec, X"0002_0000", X"0002_0101") ;
    WaitForBarrier(Sync) ;

    log("3. SendWriteResponseAsync after GetWrite: response held back until it is sent") ;
    SetAxi4Options(ManagerRec, AWID, 3) ;
    SetAxi4Options(ManagerRec, BRESP, 0) ;
    Write(ManagerRec, X"0003_0000", X"0003_0101") ;
    SendTime := now ;
    WaitForWriteTransaction(ManagerRec) ;       -- Write returns before the response
    AlertIf(now <= SendTime + 200 ns, "Write response 3 too early") ;
    AlertIf(now >= SendTime + 300 ns, "Write response 3 too late") ;
    WaitForBarrier(Sync) ;

    log("4. SendWriteResponse (blocking) after GetWrite") ;
    SetAxi4Options(ManagerRec, AWID, 4) ;
    Write(ManagerRec, X"0004_0000", X"0004_0101") ;
    SendTime := now ;
    WaitForWriteTransaction(ManagerRec) ;       -- Write returns before the response
    AlertIf(now <= SendTime + 200 ns, "Write response 4 too early") ;
    AlertIf(now >= SendTime + 300 ns, "Write response 4 too late") ;
    WaitForBarrier(Sync) ;

    log("5. Responses of different IDs out of order, same ID in order") ;
    SetAxi4Options(ManagerRec, AWID, 5) ;
    SetAxi4Options(ManagerRec, BRESP, 0) ;      -- expected OKAY
    WriteAsync(ManagerRec, X"0005_0000", X"0005_0101") ;
    SetAxi4Options(ManagerRec, AWID, 6) ;
    SetAxi4Options(ManagerRec, BRESP, 2) ;      -- expected SLVERR
    WriteAsync(ManagerRec, X"0006_0000", X"0006_0101") ;
    SetAxi4Options(ManagerRec, AWID, 5) ;
    SetAxi4Options(ManagerRec, BRESP, 3) ;      -- expected DECERR
    WriteAsync(ManagerRec, X"0005_0004", X"0005_0202") ;
    WaitForTransaction(ManagerRec) ;
    SetAxi4Options(ManagerRec, BRESP, 0) ;
    WaitForBarrier(Sync) ;

    log("6. SendWriteResponse (blocking) before the write is received: ERROR, response is queued") ;
    SetAxi4Options(ManagerRec, AWID, 7) ;
    WaitForBarrier(Sync) ;
    Write(ManagerRec, X"0007_0000", X"0007_0101") ;
    WaitForBarrier(Sync) ;

    log("7. AUTO_WRITE_RESPONSE = TRUE again") ;
    SetAxi4Options(ManagerRec, AWID, 8) ;
    Write(ManagerRec, X"0008_0000", X"0008_0101") ;

    -- Wait for outputs to propagate and signal TestDone
    WaitForClock(ManagerRec, 2) ;
    WaitForBarrier(TestDone) ;
    wait ;
  end process ManagerProc ;


  ------------------------------------------------------------
  -- SubordinateProc
  --   Generate transactions for AxiSubordinate
  ------------------------------------------------------------
  SubordinateProc : process
    variable AutoWriteResponse : boolean ;

    -- Receive a write and check address, data and AWID
    procedure CheckWrite (ExpAddr, ExpData : std_logic_vector ; ExpID : integer) is
      variable Addr : std_logic_vector(AXI_ADDR_WIDTH-1 downto 0) ;
      variable Data : std_logic_vector(AXI_DATA_WIDTH-1 downto 0) ;
      variable ID   : integer ;
    begin
      GetWrite(SubordinateRec, Addr, Data) ;
      GetAxi4Options(SubordinateRec, AWID, ID) ;
      AffirmIfEqual(Addr, ExpAddr, "Subordinate Write Addr: ") ;
      AffirmIfEqual(Data, ExpData, "Subordinate Write Data: ") ;
      AffirmIfEqual(ID,   ExpID,   "Subordinate Write AWID: ") ;
    end procedure CheckWrite ;

  begin
    WaitForClock(SubordinateRec, 2) ;

    -- 1. Default
    GetAxi4Options(SubordinateRec, AUTO_WRITE_RESPONSE, AutoWriteResponse) ;
    AffirmIfEqual(AutoWriteResponse, TRUE, "AUTO_WRITE_RESPONSE default") ;
    CheckWrite(X"0001_0000", X"0001_0101", 1) ;
    WaitForBarrier(Sync) ;

    -- 2. Response requested before the write
    SetAxi4Options(SubordinateRec, AUTO_WRITE_RESPONSE, FALSE) ;
    GetAxi4Options(SubordinateRec, AUTO_WRITE_RESPONSE, AutoWriteResponse) ;
    AffirmIfEqual(AutoWriteResponse, FALSE, "AUTO_WRITE_RESPONSE set") ;
    SetAxi4Options(SubordinateRec, BRESP, 2) ;
    SendWriteResponseAsync(SubordinateRec, 2) ;
    SetAxi4Options(SubordinateRec, BRESP, 0) ;  -- BRESP is taken when the response is requested
    WaitForBarrier(Sync) ;
    CheckWrite(X"0002_0000", X"0002_0101", 2) ;
    WaitForBarrier(Sync) ;                      -- manager Write finished

    -- 3. Response held back 20 clocks after the write is received
    CheckWrite(X"0003_0000", X"0003_0101", 3) ;
    WaitForClock(SubordinateRec, 20) ;
    SendWriteResponseAsync(SubordinateRec, 3) ;
    WaitForBarrier(Sync) ;

    -- 4. Blocking, response held back 20 clocks after the write is received
    CheckWrite(X"0004_0000", X"0004_0101", 4) ;
    WaitForClock(SubordinateRec, 20) ;
    SendWriteResponse(SubordinateRec, 4) ;
    WaitForBarrier(Sync) ;

    -- 5. Reordering: ID 6 first, then ID 5 twice in order
    CheckWrite(X"0005_0000", X"0005_0101", 5) ;
    CheckWrite(X"0006_0000", X"0006_0101", 6) ;
    CheckWrite(X"0005_0004", X"0005_0202", 5) ;
    SetAxi4Options(SubordinateRec, BRESP, 2) ;
    SendWriteResponseAsync(SubordinateRec, 6) ;
    SetAxi4Options(SubordinateRec, BRESP, 0) ;
    SendWriteResponseAsync(SubordinateRec, 5) ;
    SetAxi4Options(SubordinateRec, BRESP, 3) ;
    SendWriteResponse(SubordinateRec, 5) ;
    SetAxi4Options(SubordinateRec, BRESP, 0) ;
    WaitForBarrier(Sync) ;

    -- 6. Blocking before the write: ERROR, response is queued
    SendWriteResponse(SubordinateRec, 7) ;
    WaitForBarrier(Sync) ;
    CheckWrite(X"0007_0000", X"0007_0101", 7) ;
    WaitForBarrier(Sync) ;

    -- 7. Back to automatic responses
    SetAxi4Options(SubordinateRec, AUTO_WRITE_RESPONSE, TRUE) ;
    CheckWrite(X"0008_0000", X"0008_0101", 8) ;

    -- Wait for outputs to propagate and signal TestDone
    WaitForClock(SubordinateRec, 2) ;
    WaitForBarrier(TestDone) ;
    wait ;
  end process SubordinateProc ;


end SubordinateWriteResponse ;

Configuration TbAxi4_SubordinateWriteResponse of TbAxi4 is
  for TestHarness
    for TestCtrl_1 : TestCtrl
      use entity work.TestCtrl(SubordinateWriteResponse) ;
    end for ;
  end for ;
end TbAxi4_SubordinateWriteResponse ;
