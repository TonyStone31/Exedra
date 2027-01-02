unit DeskIrcBans;

{ Who is banned or quieted in a channel of My IRC. The site asks the
  network; the answer is read here as it comes in. An operator of the
  channel takes the chosen lines off. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, LCLType, fpjson, DeskNet;

type
  TIrcBansForm = class(TForm)
    Head: TPanel;
    Which: TComboBox;
    WhichLabel, Note: TLabel;
    Masks: TListView;
    Foot: TPanel;
    RemoveButton, RefreshButton, CloseButton: TButton;
    Wait: TTimer;
    procedure FormShow(Sender: TObject);
    procedure WhichChange(Sender: TObject);
    procedure MasksSelect(Sender: TObject; Item: TListItem; Selected: boolean);
    procedure MasksKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure RemoveClick(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
    procedure WaitTimer(Sender: TObject);
  private
    Target: TApiTarget;
    Window: int64;
    Round: integer;          // an answer to an older question is dropped
    Busy, Runs: boolean;
    function ListName: string;
    procedure Load(const Remove: string);
    procedure Asked(Job: TApiJob);
    procedure Came(Job: TApiJob);
    procedure Put(Answer: TJSONObject);
    procedure Failed(const Why: string);
    procedure Controls_;
  public
    destructor Destroy; override;
  end;

{ The list of the channel in Window, which is called Channel. }
procedure ShowBans(Window: int64; const Channel: string);

implementation

uses
  DeskIrc, DeskView;

{$R *.lfm}

const
  MostAtOnce = 60;  // the site takes no more in one go

destructor TIrcBansForm.Destroy;
begin
  ApiForgetReceiver(Self);
  inherited Destroy;
end;

function TIrcBansForm.ListName: string;
begin
  Result := 'bans';
  if Which.ItemIndex = 1 then
    Result := 'quiets';
end;

procedure TIrcBansForm.Controls_;
begin
  RemoveButton.Visible := Runs;
  RemoveButton.Enabled := Runs and not Busy and (Masks.SelCount > 0);
  RefreshButton.Enabled := not Busy;
end;

procedure TIrcBansForm.FormShow(Sender: TObject);
begin
  Load('');
end;

{ Remove has the masks to take off first, one on each line. }
procedure TIrcBansForm.Load(const Remove: string);
begin
  if not ApiTargetCurrent(Target) then
    Exit;
  Inc(Round);
  Wait.Enabled := False;
  Busy := True;
  if Remove = '' then
    Masks.Items.Clear;
  Note.Caption := 'Asking the network...';
  Controls_;
  ApiPostAsync('/api/myirc/masks', ['buffer', IntToStr(Window), 'list', ListName, 'remove', Remove], @Asked, Round);
end;

procedure TIrcBansForm.Failed(const Why: string);
begin
  Busy := False;
  Masks.Items.Clear;
  Note.Caption := Why;
  Controls_;
end;

procedure TIrcBansForm.Asked(Job: TApiJob);
begin
  if Job.Tag <> Round then
    Exit;
  if Job.Error <> '' then
    Failed(Job.Error)
  else
    Wait.Enabled := True;
end;

procedure TIrcBansForm.WaitTimer(Sender: TObject);
begin
  Wait.Enabled := False;
  ApiGetAsync('/api/myirc/masks?buffer=' + IntToStr(Window) + '&list=' + ListName, @Came, Round);
end;

procedure TIrcBansForm.Came(Job: TApiJob);
var
  Answer: TJSONObject;
begin
  if Job.Tag <> Round then
    Exit;
  if Job.Error <> '' then
  begin
    Failed(Job.Error);
    Exit;
  end;
  Answer := Job.ObjectJSON;
  try
    if Answer.Get('state', '') = 'waiting' then
      Wait.Enabled := True
    else if Answer.Get('state', '') = 'none' then
      Failed('This network is not connected.')
    else
      Put(Answer);
  finally
    Answer.Free;
  end;
end;

procedure TIrcBansForm.Put(Answer: TJSONObject);
var
  Item: TJSONEnum;
  One: TJSONObject;
  Row: TListItem;
  Problem, When: string;
begin
  Busy := False;
  Runs := Answer.Get('operator', False);
  Which.Visible := Answer.Get('quiets', False);
  WhichLabel.Visible := Which.Visible;
  Masks.Items.BeginUpdate;
  try
    Masks.Items.Clear;
    for Item in ArrayOf(Answer, 'items') do
    begin
      One := TJSONObject(Item.Value);
      Row := Masks.Items.Add;
      Row.Caption := IrcPlain(One.Get('mask', ''));
      Row.SubItems.Add(IrcPlain(One.Get('by', '')));
      When := One.Get('at', '');
      if When <> '' then
        When := FormatDateTime('yyyy-mm-dd', LocalTime(When));
      Row.SubItems.Add(When);
    end;
  finally
    Masks.Items.EndUpdate;
  end;
  Problem := IrcPlain(Answer.Get('problem', ''));
  if Problem <> '' then
    Note.Caption := Problem
  else if Masks.Items.Count = 0 then
    Note.Caption := 'Nobody is on this list.'
  else if not Runs then
    Note.Caption := 'Only the channel''s operators can remove a line.'
  else
    Note.Caption := 'Each line is an address. * stands for anything.';
  Controls_;
end;

procedure TIrcBansForm.WhichChange(Sender: TObject);
begin
  Load('');
end;

procedure TIrcBansForm.MasksSelect(Sender: TObject; Item: TListItem; Selected: boolean);
begin
  Controls_;
end;

procedure TIrcBansForm.MasksKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
begin
  if (Key = VK_DELETE) and (Shift = []) then
  begin
    Key := 0;
    RemoveClick(nil);
  end;
end;

procedure TIrcBansForm.RemoveClick(Sender: TObject);
var
  I, Count: integer;
  Chosen: string;
begin
  if not Runs or Busy then
    Exit;
  Chosen := '';
  Count := 0;
  for I := 0 to Masks.Items.Count - 1 do
    if Masks.Items[I].Selected and (Count < MostAtOnce) then
    begin
      Chosen := Chosen + Masks.Items[I].Caption + #10;
      Inc(Count);
    end;
  if Chosen <> '' then
    Load(Chosen);
end;

procedure TIrcBansForm.RefreshClick(Sender: TObject);
begin
  Load('');
end;

procedure ShowBans(Window: int64; const Channel: string);
var
  F: TIrcBansForm;
begin
  F := TIrcBansForm.Create(Application);
  try
    F.Caption := 'Banned people in ' + Channel;
    F.Target := ApiTarget;
    F.Window := Window;
    F.ShowModal;
  finally
    F.Free;
  end;
end;

end.
