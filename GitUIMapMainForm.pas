{
    Copyright (C) 2026 VCC
    creation date: 25 Nov 2026
    initial release date: 25 Nov 2026

    author: VCC
    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"),
    to deal in the Software without restriction, including without limitation
    the rights to use, copy, modify, merge, publish, distribute, sublicense,
    and/or sell copies of the Software, and to permit persons to whom the
    Software is furnished to do so, subject to the following conditions:
    The above copyright notice and this permission notice shall be included
    in all copies or substantial portions of the Software.
    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
    EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
    MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
    IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
    DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
    TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE
    OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
}


unit GitUIMapMainForm;

{$mode objfpc}{$H+}

interface

uses
  LCLType, Classes, SysUtils, Forms, Controls, Graphics, Dialogs, ExtCtrls,
  StdCtrls, ComCtrls, VirtualTrees, GitUIMapPlugins;

type
  TCommit = record
    ID: string;
    Timestamp: string;
    Author: string;
    EMail: string;
    Message: string;
  end;

  TCommitArr = array of TCommit;

  TPlugin = record
    PluginHandle: THandle;
    InitPluginProc: TInitPlugin;
    ExecPluginProc: TExecPlugin;
    DonePluginProc: TDonePlugin;
  end;

  TPluginArr = array of TPlugin;


  { TfrmGitUIMapMain }

  TfrmGitUIMapMain = class(TForm)
    btnBrowseRepo: TButton;
    btnGetMap: TButton;
    btnPlugins: TButton;
    btnBatchRun: TButton;
    btnLoadProject: TButton;
    btnSaveProject: TButton;
    btnStop: TButton;
    btnCopyTable: TButton;
    grpBatchExecution: TGroupBox;
    lblGeneratingTable: TLabel;
    lblCommands: TLabel;
    lblCommits: TLabel;
    lbeRepoPath: TLabeledEdit;
    lblFiles: TLabel;
    memLog: TMemo;
    memCommands: TMemo;
    prbBatchRun: TProgressBar;
    rdgrpBatchExecDir: TRadioGroup;
    SelectDirectoryDialog1: TSelectDirectoryDialog;
    vstFiles: TVirtualStringTree;
    vstMap: TVirtualStringTree;
    procedure btnBatchRunClick(Sender: TObject);
    procedure btnBrowseRepoClick(Sender: TObject);
    procedure btnCopyTableClick(Sender: TObject);
    procedure btnGetMapClick(Sender: TObject);
    procedure btnLoadProjectClick(Sender: TObject);
    procedure btnPluginsClick(Sender: TObject);
    procedure btnSaveProjectClick(Sender: TObject);
    procedure btnStopClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure vstFilesGetText(Sender: TBaseVirtualTree; Node: PVirtualNode;
      Column: TColumnIndex; TextType: TVSTTextType; var CellText: string);
    procedure vstMapGetText(Sender: TBaseVirtualTree; Node: PVirtualNode;
      Column: TColumnIndex; TextType: TVSTTextType; var CellText: string);
    procedure vstMapKeyUp(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure vstMapMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
  private
    FCommits: TCommitArr;
    FFilesPerCommit: TStringArray;
    FListOfPlugins: TStringList;
    FBatchRunning: Boolean;

    procedure AddToLog(AMsg: string);
    procedure LoadSettingsFromIni;
    procedure SaveSettingsToIni;

    procedure GetMap;
    procedure GetFilesPerCommit(ACommitShortHash: string; AListOfFiles: TStringList);
    procedure GetCommitFiles(ACommitShortHash: string);
    function GetPluginIndexByName(APluginName: string): Integer;
    procedure ExecPlugin(var AAllPlugins: TPluginArr; APluginName: string; ACommitIdx: Integer);
    procedure ExecuteAllCommands(var AAllPlugins: TPluginArr; ACommitIndex: Integer);
  public

  end;

var
  frmGitUIMapMain: TfrmGitUIMapMain;


implementation

{$R *.frm}

uses
  GitUIMapPluginsForm, GitUIMapUtils, IniFiles, Clipbrd;

const
  CParamDelim = '||||';

{ TfrmGitUIMapMain }


procedure TfrmGitUIMapMain.AddToLog(AMsg: string);
begin
  memLog.Lines.Add(DateTimeToStr(Now) + '  ' + AMsg);
end;


procedure LocalAddToLog(AMsg: string);
begin
  frmGitUIMapMain.AddToLog(AMsg);
end;


procedure AppProcMsg;
begin
  Application.ProcessMessages;
end;


procedure TfrmGitUIMapMain.LoadSettingsFromIni;
var
  Ini: TMemIniFile;
  i, n: Integer;
begin
  Ini := TMemIniFile.Create(ExtractFilePath(ParamStr(0)) + 'GetUIMap.ini');
  try
    Left := Ini.ReadInteger('Settings', 'Left', Left);
    Top := Ini.ReadInteger('Settings', 'Top', Top);
    Width := Ini.ReadInteger('Settings', 'Width', Width);
    Height := Ini.ReadInteger('Settings', 'Height', Height);

    FListOfPlugins.Clear;
    n := Ini.ReadInteger('Plugins', 'Count', 0);
    for i := 0 to n - 1 do
      FListOfPlugins.Add(Ini.ReadString('Plugins', 'Plugin_' + IntToStr(i), ''));
  finally
    Ini.Free;
  end;
end;


procedure TfrmGitUIMapMain.SaveSettingsToIni;
var
  Ini: TMemIniFile;
  i: Integer;
begin
  Ini := TMemIniFile.Create(ExtractFilePath(ParamStr(0)) + 'GetUIMap.ini');
  try
    Ini.WriteInteger('Settings', 'Left', Left);
    Ini.WriteInteger('Settings', 'Top', Top);
    Ini.WriteInteger('Settings', 'Width', Width);
    Ini.WriteInteger('Settings', 'Height', Height);

    Ini.WriteInteger('Plugins', 'Count', FListOfPlugins.Count);
    for i := 0 to FListOfPlugins.Count - 1 do
      Ini.WriteString('Plugins', 'Plugin_' + IntToStr(i), FListOfPlugins.Strings[i]);

    Ini.UpdateFile;
  finally
    Ini.Free;
  end;
end;


procedure TfrmGitUIMapMain.GetMap;
var
  GitParams, GitOutput: TStringList;
  s: string;
  i: Integer;
begin
  vstMap.RootNodeCount := 0;
  SetLength(FCommits, 0);

  GitOutput := TStringList.Create;
  GitParams := TStringList.Create;
  try
    GitParams.Add('--no-pager');
    GitParams.Add('log');
    GitParams.Add('--pretty=format:''%h' + CParamDelim + '%ad' + CParamDelim + '%an' + CParamDelim + '%ae' + CParamDelim + '%s''');
    GitParams.Add('--date=iso');

    ExecGit(lbeRepoPath.Text, GitParams, GitOutput, @LocalAddToLog, @AppProcMsg);

    if GitOutput.Count = 0 then
      Exit;

    //Parsing GitOutput
    //AddToLog('Git output:');
    //AddToLog(#13#10 + GitOutput.Text);

    SetLength(FCommits, GitOutput.Count);
    for i := 0 to Length(FCommits) - 1 do
    begin
      s := GitOutput.Strings[i];

      if (s > '') and (s[1] = '''') then
        Delete(s, 1, 1);

      if (s > '') and (s[Length(s)] = '''') then
        Delete(s, Length(s), 1);

      FCommits[i].ID := Copy(s, 1, Pos(CParamDelim, s) - 1);
      Delete(s, 1, Pos(CParamDelim, s) + Length(CParamDelim) - 1);

      FCommits[i].Timestamp := Copy(s, 1, Pos(CParamDelim, s) - 1);
      Delete(s, 1, Pos(CParamDelim, s) + Length(CParamDelim) - 1);

      FCommits[i].Author := Copy(s, 1, Pos(CParamDelim, s) - 1);
      Delete(s, 1, Pos(CParamDelim, s) + Length(CParamDelim) - 1);

      FCommits[i].EMail := Copy(s, 1, Pos(CParamDelim, s) - 1);
      Delete(s, 1, Pos(CParamDelim, s) + Length(CParamDelim) - 1);

      FCommits[i].Message := s; //Copy(s, 1, Pos(CParamDelim, s) - 1);
      //Delete(s, 1, Pos(CParamDelim, s) + Length(CParamDelim) - 1);
    end;
  finally
    GitOutput.Free;
    GitParams.Free;
  end;

  vstMap.RootNodeCount := Length(FCommits);
end;


procedure TfrmGitUIMapMain.GetFilesPerCommit(ACommitShortHash: string; AListOfFiles: TStringList);
var
  GitParams, GitOutput: TStringList;
  i: Integer;
begin
  GitOutput := TStringList.Create;
  GitParams := TStringList.Create;
  try
    GitParams.Add('--no-pager');
    GitParams.Add('ls-tree');
    GitParams.Add('-r');
    GitParams.Add('--name-only');
    //GitParams.Add('-z');
    GitParams.Add(ACommitShortHash);

    ExecGit(lbeRepoPath.Text, GitParams, GitOutput, @LocalAddToLog, @AppProcMsg);

    if GitOutput.Count = 0 then
      Exit;

    //Parsing GitOutput
    //AddToLog('Git output:');
    //AddToLog(#13#10 + GitOutput.Text);

    //AListOfFiles.Assign(GitOutput);  //this does not do #10 to #13#10 conversion, so iterate:
    for i := 0 to GitOutput.Count - 1 do
      AListOfFiles.Add(GitOutput.Strings[i]);
  finally
    GitOutput.Free;
    GitParams.Free;
  end;
end;


procedure TfrmGitUIMapMain.GetCommitFiles(ACommitShortHash: string);
var
  i: Integer;
  ListOfFiles: TStringList;
begin
  vstFiles.RootNodeCount := 0;
  SetLength(FFilesPerCommit, 0);

  ListOfFiles := TStringList.Create;
  try
    GetFilesPerCommit(ACommitShortHash, ListOfFiles);

    SetLength(FFilesPerCommit, ListOfFiles.Count);
    for i := 0 to Length(FFilesPerCommit) - 1 do
      FFilesPerCommit[i] := ListOfFiles.Strings[i];
  finally
    ListOfFiles.Free;
  end;

  vstFiles.RootNodeCount := Length(FFilesPerCommit);
end;


procedure TfrmGitUIMapMain.btnBrowseRepoClick(Sender: TObject);
var
  SelDir: TSelectDirectoryDialog;
begin
  SelDir := TSelectDirectoryDialog.Create(nil);
  try
    SelDir.InitialDir := lbeRepoPath.Text;
    if not SelDir.Execute then
      Exit;

    lbeRepoPath.Text := SelDir.FileName;
  finally
    SelDir.Free;
  end;
end;


procedure TfrmGitUIMapMain.btnCopyTableClick(Sender: TObject);
var
  Content, ListOfFiles: TStringList;
  i: Integer;
  s: string;
begin
  btnCopyTable.Enabled := False;
  lblGeneratingTable.Show;
  try
    Content := TStringList.Create;
    ListOfFiles := TStringList.Create;
    try
      ListOfFiles.LineBreak := #4#5;

      for i := 0 to Length(FCommits) - 1 do
      begin
        s := IntToStr(Length(FCommits) - i - 1) + #9 +
             FCommits[i].ID + #9 +
             FCommits[i].Timestamp + #9 +
             FCommits[i].Author + #9 +
             FCommits[i].EMail + #9 +
             FCommits[i].Message;

        ListOfFiles.Clear;
        GetFilesPerCommit(FCommits[i].ID, ListOfFiles);
        s := s + #9 + ListOfFiles.Text;
        Content.Add(s);
      end;

      Clipboard.AsText := IntToStr(Length(FCommits)) + ' commit(s): ' + #13#10 + Content.Text;
    finally
      Content.Free;
      ListOfFiles.Free;
    end;
  finally
    btnCopyTable.Enabled := True;
    lblGeneratingTable.Hide;
  end;
end;


function TfrmGitUIMapMain.GetPluginIndexByName(APluginName: string): Integer; //index of - without case sensitive, without path, without ext
var
  i: Integer;
  FileNameOnly: string;
begin
  Result := -1;
  APluginName := UpperCase(APluginName);
  if Pos('.', APluginName) > 0 then
    Delete(APluginName, Pos('.', APluginName), MaxInt);   //remove extension, just in case

  for i := 0 to FListOfPlugins.Count - 1 do
  begin
    FileNameOnly := UpperCase(ExtractFileName(FListOfPlugins.Strings[i]));
    if Pos('.', FileNameOnly) > 0 then
      Delete(FileNameOnly, Pos('.', FileNameOnly), MaxInt);   //remove extension, just in case

    if FileNameOnly = APluginName then
    begin
      Result := i;
      Exit;
    end;
  end;
end;


procedure PluginOutputCallback(AAOutput: Pointer; AAOutputLen: DWord); cdecl;
var
  s: string;
begin
  if AAOutputLen > 10000000 then
    AAOutputLen := 10000000;

  SetLength(s, AAOutputLen);
  Move(AAOutput^, s[1], AAOutputLen);

  LocalAddToLog('[Plugin]: ' + s);
end;


procedure TfrmGitUIMapMain.ExecPlugin(var AAllPlugins: TPluginArr; APluginName: string; ACommitIdx: Integer);
var
  Idx: Integer;
  Repo, ListOfFilesStr: string;
  ListOfFiles: TStringList;
begin
  Idx := GetPluginIndexByName(APluginName);
  if Idx = -1 then
  begin
    AddToLog('Error executing plugin "' + APluginName + '". It can''t be found by name. Plese verify the name and format.');
    Exit;
  end;

  Repo := lbeRepoPath.Text;

  ListOfFiles := TStringList.Create;
  try
    ListOfFiles.LineBreak := #13#10; //required by plugins for #4#5 conversion
    GetFilesPerCommit(FCommits[ACommitIdx].ID, ListOfFiles);
    ListOfFilesStr := ListOfFiles.Text;

    AAllPlugins[Idx].ExecPluginProc(@Repo[1], Length(Repo),
                                    @FCommits[ACommitIdx].ID[1], Length(FCommits[ACommitIdx].ID),
                                    @FCommits[ACommitIdx].Timestamp[1], Length(FCommits[ACommitIdx].Timestamp),
                                    @FCommits[ACommitIdx].Author[1], Length(FCommits[ACommitIdx].Author),
                                    @FCommits[ACommitIdx].EMail[1], Length(FCommits[ACommitIdx].EMail),
                                    @FCommits[ACommitIdx].Message[1], Length(FCommits[ACommitIdx].Message),
                                    @ListOfFilesStr[1], Length(ListOfFilesStr), @PluginOutputCallback);

  finally
    ListOfFiles.Free;
  end;
end;


procedure TfrmGitUIMapMain.ExecuteAllCommands(var AAllPlugins: TPluginArr; ACommitIndex: Integer);
var
  i, j: Integer;
  TempCmd, s, PluginName: string;
  AppParams, AppParamsBlanks, AppOutput: TStringList;
begin
  for i := 0 to memCommands.Lines.Count - 1 do
  begin
    s := memCommands.Lines.Strings[i];
    if s = '' then
      Continue;

    if Pos('PLUGIN.', UpperCase(s)) = 1 then
    begin
      PluginName := Copy(s, Length('PLUGIN.') + 1, MaxInt);
      ExecPlugin(AAllPlugins, PluginName, ACommitIndex);
    end
    else
    begin  //plain command
      if Pos(' ', s) > 0 then
        TempCmd := Copy(s, 1, Pos(' ', s) - 1)
      else
        TempCmd := s;

      AppParams := TStringList.Create;
      AppParamsBlanks := TStringList.Create;
      AppOutput := TStringList.Create;
      try
        AppParamsBlanks.LineBreak := ' '; //empty items will result if there are "multi-blanks", like '  ' or '   ' etc.
        if Pos(' ', s) > 0 then
        begin
          AppParamsBlanks.Text := Copy(s, Pos(' ', s) + 1, MaxInt);

          for j := 0 to AppParamsBlanks.Count - 1 do
            AppParams.Add(AppParamsBlanks.Strings[j]); //convert from #32 to #13#10 (or #10)
        end;

        try
          AddToLog('[App ' + TempCmd + ' params (' + IntToStr(AppParams.Count) + ')]: ' + AppParams.Text);
          ExecApp(TempCmd, lbeRepoPath.Text, AppParams, AppOutput, @AppProcMsg);
          AddToLog('[App ' + TempCmd + ']: ' + AppOutput.Text);
        except
          on E: Exception do
            AddToLog('[App ' + TempCmd + ' ex]: ' + E.Message);
        end;
      finally
        AppParams.Free;
        AppParamsBlanks.Free;
        AppOutput.Free;
      end;
    end;
  end;
end;


procedure TfrmGitUIMapMain.btnBatchRunClick(Sender: TObject);
var
  AllPlugins: TPluginArr;
  FailedLoading: Boolean;
  i: Integer;

  procedure UnloadAllPlugins;
  var
    i: Integer;
  begin
    for i := 0 to Length(AllPlugins) - 1 do
      if AllPlugins[i].PluginHandle <> 0 then
        FreeLibrary(AllPlugins[i].PluginHandle);
  end;
begin
  btnBatchRun.Enabled := False;
  btnStop.Visible := True;
  FBatchRunning := True;
  Application.ProcessMessages;

  try
    SetLength(AllPlugins, FListOfPlugins.Count);
    for i := 0 to Length(AllPlugins) - 1 do
      AllPlugins[i].PluginHandle := 0;

    FailedLoading := False;
    for i := 0 to Length(AllPlugins) - 1 do
    begin
      if not FileExists(FListOfPlugins.Strings[i]) then
      begin
        FailedLoading := True;
        AddToLog('Plugin not found at: ' + FListOfPlugins.Strings[i]);
        Break;
      end;

      AllPlugins[i].PluginHandle := LoadLibrary(FListOfPlugins.Strings[i]);
      if AllPlugins[i].PluginHandle = 0 then
      begin
        FailedLoading := True;
        AddToLog('Error loading plugin at: ' + FListOfPlugins.Strings[i]);
        Break;
      end;
    end;

    if FailedLoading then
    begin
      UnloadAllPlugins;
      Exit;
    end;

    for i := 0 to Length(AllPlugins) - 1 do
    begin
      AllPlugins[i].InitPluginProc := TInitPlugin(GetProcAddress(AllPlugins[i].PluginHandle, 'InitPlugin'));
      AllPlugins[i].ExecPluginProc := TExecPlugin(GetProcAddress(AllPlugins[i].PluginHandle, 'ExecPlugin'));
      AllPlugins[i].DonePluginProc := TDonePlugin(GetProcAddress(AllPlugins[i].PluginHandle, 'DonePlugin'));

      if AllPlugins[i].InitPluginProc = nil then
      begin
        AddToLog('Error getting address of InitPlugin at ' + FListOfPlugins.Strings[i]);
        FailedLoading := True;
        Break;
      end;

      if AllPlugins[i].ExecPluginProc = nil then
      begin
        AddToLog('Error getting address of ExecPlugin at ' + FListOfPlugins.Strings[i]);
        FailedLoading := True;
        Break;
      end;

      if AllPlugins[i].DonePluginProc = nil then
      begin
        AddToLog('Error getting address of DonePlugin at ' + FListOfPlugins.Strings[i]);
        FailedLoading := True;
        Break;
      end;
    end;

    if FailedLoading then
    begin
      UnloadAllPlugins;
      Exit;
    end;

    for i := 0 to Length(AllPlugins) - 1 do
    begin
      try
        AllPlugins[i].InitPluginProc;
      except
        on E: Exception do
        begin
          AddToLog('Error initializing plugin at ' + FListOfPlugins.Strings[i]);
          FailedLoading := True;
          Break;
        end;
      end;
    end;

    if FailedLoading then
    begin
      UnloadAllPlugins;
      Exit;
    end;

    try
      try
        prbBatchRun.Max := Length(FCommits);

        if rdgrpBatchExecDir.ItemIndex = 1 then  //last commit to first
        begin
          for i := 0 to Length(FCommits) - 1 do   //last commit is at index 0
          begin
            ExecuteAllCommands(AllPlugins, i);
            prbBatchRun.Position := i;
            Application.ProcessMessages;

            if not FBatchRunning then
              Break;
          end;
        end
        else                                     //first commit to last
        begin
          for i := Length(FCommits) - 1 downto 0 do   //last commit is at index 0
          begin
            ExecuteAllCommands(AllPlugins, i);
            prbBatchRun.Position := prbBatchRun.Max - i + 1;
            Application.ProcessMessages;

            if not FBatchRunning then
              Break;
          end;
        end;
      finally
        for i := 0 to Length(AllPlugins) - 1 do
        begin
          try
            AllPlugins[i].DonePluginProc;
          except
            on E: Exception do
            begin
              AddToLog('Error finalizing plugin at ' + FListOfPlugins.Strings[i]);
              //Break;  //Do not break, continue with the oters.
            end;
          end;
        end;
      end;
    finally
      UnloadAllPlugins;
    end;
  finally
    btnBatchRun.Enabled := True;
    btnStop.Visible := False;
    FBatchRunning := False;
  end;
end;


procedure TfrmGitUIMapMain.btnGetMapClick(Sender: TObject);
var
  ErrMsg: string;
begin
  btnGetMap.Enabled := False;
  vstMap.BeginUpdate;
  try
    try
      AddToLog('Get map from: ' + lbeRepoPath.Text);
      GetMap;
      AddToLog('Done getting map.');
    except
      on E: Exception do
      begin
        ErrMsg := E.Message;
        if Pos('Failed to execute', ErrMsg) > 0 then
          ErrMsg := ErrMsg + #13#10 + 'Is git installed?';

        AddToLog('GetMap Ex: ' + ErrMsg);
      end;
    end;
  finally
    btnGetMap.Enabled := True;
    vstMap.EndUpdate;
  end;
end;


procedure TfrmGitUIMapMain.btnLoadProjectClick(Sender: TObject);
var
  Ini: TMemIniFile;
  i, n: Integer;
  OpenDialog: TOpenDialog;
begin
  OpenDialog := TOpenDialog.Create(nil);
  try
    OpenDialog.Filter := 'GitUIMap projects (*.gmap)|*.gmap|All files (*.*)|*.*';
    if not OpenDialog.Execute then
      Exit;

    Ini := TMemIniFile.Create(OpenDialog.FileName);
    try
      lbeRepoPath.Text := Ini.ReadString('Exec', 'RepoPath', '');
      rdgrpBatchExecDir.ItemIndex := Ini.ReadInteger('Exec', 'BatchExecDir', rdgrpBatchExecDir.ItemIndex);

      memCommands.Lines.Clear;
      n := Ini.ReadInteger('Commands', 'Count', 0);
      for i := 0 to n - 1 do
        memCommands.Lines.Add(Ini.ReadString('Commands', 'Cmd_' + IntToStr(i), ''));
    finally
      Ini.Free;
    end;
  finally
    OpenDialog.Free;
  end;
end;


procedure TfrmGitUIMapMain.btnSaveProjectClick(Sender: TObject);
var
  Ini: TMemIniFile;
  i: Integer;
  SaveDialog: TSaveDialog;
begin
  SaveDialog := TSaveDialog.Create(nil);
  try
    SaveDialog.Filter := 'GitUIMap projects (*.gmap)|*.gmap|All files (*.*)|*.*';
    if not SaveDialog.Execute then
      Exit;

    if ExtractFileExt(SaveDialog.FileName) = '' then
      SaveDialog.FileName := SaveDialog.FileName + '.gmap';

    Ini := TMemIniFile.Create(SaveDialog.FileName);
    try
      Ini.WriteString('Exec', 'RepoPath', lbeRepoPath.Text);
      Ini.WriteInteger('Exec', 'BatchExecDir', rdgrpBatchExecDir.ItemIndex);

      Ini.WriteInteger('Commands', 'Count', memCommands.Lines.Count);
      for i := 0 to memCommands.Lines.Count - 1 do
        Ini.WriteString('Commands', 'Cmd_' + IntToStr(i), memCommands.Lines.Strings[i]);

      Ini.UpdateFile;
    finally
      Ini.Free;
    end;
  finally
    SaveDialog.Free;
  end;
end;


procedure TfrmGitUIMapMain.btnStopClick(Sender: TObject);
begin
  FBatchRunning := False;
end;


procedure TfrmGitUIMapMain.btnPluginsClick(Sender: TObject);
begin
  if not EditPlugins(FListOfPlugins) then
    Exit;
end;




procedure TfrmGitUIMapMain.FormCreate(Sender: TObject);
begin
  SetLength(FCommits, 0);
  SetLength(FFilesPerCommit, 0);
  FListOfPlugins := TStringList.Create;
  FBatchRunning := False;

  LoadSettingsFromIni;
end;


procedure TfrmGitUIMapMain.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FListOfPlugins);
end;


procedure TfrmGitUIMapMain.FormClose(Sender: TObject;
  var CloseAction: TCloseAction);
begin
  SaveSettingsToIni;
end;


procedure TfrmGitUIMapMain.vstMapGetText(Sender: TBaseVirtualTree;
  Node: PVirtualNode; Column: TColumnIndex; TextType: TVSTTextType;
  var CellText: string);
begin
  try
    case Column of
      0: CellText := IntToStr(Length(FCommits) - Node^.Index - 1);
      1: CellText := FCommits[Node^.Index].ID;
      2: CellText := FCommits[Node^.Index].Timestamp;
      3: CellText := FCommits[Node^.Index].Author;
      4: CellText := FCommits[Node^.Index].EMail;
      5: CellText := FCommits[Node^.Index].Message;
    end;

  except
    on E: Exception do
      CellText := E.Message;
  end;
end;


procedure TfrmGitUIMapMain.vstMapKeyUp(Sender: TObject; var Key: Word;
  Shift: TShiftState);
var
  Node: PVirtualNode;
begin
  if Key in [VK_LEFT, VK_RIGHT, VK_UP, VK_DOWN, VK_PRIOR, VK_NEXT, VK_HOME, VK_END] then
  begin
    Node := vstMap.GetFirstSelected;
    if Node = nil then
      Exit;

    GetCommitFiles(FCommits[Node^.Index].ID);
  end;
end;


procedure TfrmGitUIMapMain.vstMapMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  Node: PVirtualNode;
begin
  Node := vstMap.GetFirstSelected;
  if Node = nil then
    Exit;

  GetCommitFiles(FCommits[Node^.Index].ID);
end;


procedure TfrmGitUIMapMain.vstFilesGetText(Sender: TBaseVirtualTree;
  Node: PVirtualNode; Column: TColumnIndex; TextType: TVSTTextType;
  var CellText: string);
begin
  try
    CellText := FFilesPerCommit[Node^.Index];
  except
    on E: Exception do
      CellText := E.Message;
  end;
end;


end.

