unit DeskIrcNet;

{ A network of My IRC: added, or its settings changed. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ButtonPanel, fpjson, DeskNet;

type
  TIrcNetForm = class(TForm)
    Body: TPanel;
    ChoiceLabel, HostLabel, PortLabel, NameLabel, NickLabel, AltLabel, RealLabel, Note, Wrong: TLabel;
    Choice: TComboBox;
    HostEdit, PortEdit, NameEdit, NickEdit, AltEdit, RealEdit: TEdit;
    Buttons: TButtonPanel;
    procedure ChoiceChange(Sender: TObject);
    procedure SendClick(Sender: TObject);
  private
    Target: TApiTarget;
    Servers: TJSONArray;
    Net: TJSONObject;
    Id: int64;
    procedure Say(const Words: string);
    procedure Sent(Job: TApiJob);
  public
    destructor Destroy; override;
  end;

{ Adds a network, or changes Net when it is not nil.  Data is the server's
  list, Nick what a new one starts with.  Returns the network's id, 0 when
  nothing was sent. }
function EditNetwork(Data, Net: TJSONObject; const Nick: string): int64;

implementation

uses
  Dialogs, DeskIrc;

  {$R *.lfm}

destructor TIrcNetForm.Destroy;
begin
  ApiForgetReceiver(Self);
  inherited Destroy;
end;

{ The choices are the site's servers in order, then the one typed in. }
procedure TIrcNetForm.ChoiceChange(Sender: TObject);
var
  Own: boolean;
begin
  Own := Choice.Items.Objects[Choice.ItemIndex] = nil;
  HostLabel.Visible := Own;
  HostEdit.Visible := Own;
  PortLabel.Visible := Own;
  PortEdit.Visible := Own;
  NameLabel.Visible := Own;
  NameEdit.Visible := Own;
end;

procedure TIrcNetForm.Say(const Words: string);
begin
  Wrong.Caption := Words;
  Wrong.Visible := Words <> '';
end;

procedure TIrcNetForm.SendClick(Sender: TObject);
var
  One: TJSONObject;
  Host, Port, Title: string;
begin
  if not ApiTargetCurrent(Target) then
    Exit;
  Say('');
  One := TJSONObject(Choice.Items.Objects[Choice.ItemIndex]);
  Host := Trim(HostEdit.Text);
  Port := Trim(PortEdit.Text);
  Title := Trim(NameEdit.Text);
  if One <> nil then
  begin
    Host := One.Get('host', '');
    Port := IntToStr(One.Get('port', 6697));
    Title := One.Get('name', '');
  end;
  if Title = '' then
    Title := Host;
  if Host = '' then
    Say('Type the address of the server.')
  else if Trim(NickEdit.Text) = '' then
    Say('Type the nick you want.')
  else
  begin
    Buttons.OKButton.Enabled := False;
    ApiPostAsync('/api/myirc/network', ['id', IntToStr(Id), 'name', Title, 'host', Host, 'port', Port, 'nick', Trim(NickEdit.Text), 'alt',
      Trim(AltEdit.Text), 'realname', Trim(RealEdit.Text)], @Sent);
  end;
end;

procedure TIrcNetForm.Sent(Job: TApiJob);
begin
  Buttons.OKButton.Enabled := True;
  if Job.Error <> '' then
  begin
    Say(Job.Error);
    Exit;
  end;
  with Job.ObjectJSON do
  try
    Id := Get('id', Id);
  finally
    Free;
  end;
  ModalResult := mrOk;
end;

function EditNetwork(Data, Net: TJSONObject; const Nick: string): int64;
var
  F: TIrcNetForm;
  Item: TJSONEnum;
  S: TJSONObject;
begin
  Result := 0;
  F := TIrcNetForm.Create(Application);
  try
    F.Buttons.OKButton.ModalResult := mrNone;
    // copies: the list may be read again while the window is open
    F.Servers := IrcList(Data, 'servers').Clone as TJSONArray;
    if Net <> nil then
      F.Net := Net.Clone as TJSONObject;
    Net := F.Net;
    F.Target := ApiTarget;
    F.NickEdit.Text := Nick;
    F.PortEdit.Text := '6697';
    for Item in F.Servers do
    begin
      S := TJSONObject(Item.Value);
      F.Choice.Items.AddObject(S.Get('name', '') + ' (' + S.Get('host', '') + ')', S);
      if (Net <> nil) and (S.Get('host', '') = Net.Get('host', '')) and (S.Get('port', 0) = Net.Get('port', 0)) then
        F.Choice.ItemIndex := F.Choice.Items.Count - 1;
    end;
    if Data.Get('any_server', False) then
    begin
      F.Choice.Items.AddObject('Another server...', nil);
      if (Net <> nil) and (F.Choice.ItemIndex < 0) then
        F.Choice.ItemIndex := F.Choice.Items.Count - 1;
    end
    else if (Net <> nil) and (F.Choice.ItemIndex < 0) then
    begin
      // one the site no longer lists
      F.Choice.Items.AddObject(Net.Get('name', '') + ' (' + Net.Get('host', '') + ')', Net);
      F.Choice.ItemIndex := F.Choice.Items.Count - 1;
    end;
    if F.Choice.Items.Count = 0 then
    begin
      MessageDlg('The people running this site have not listed any IRC network yet.', mtInformation, [mbOK], 0);
      Exit;
    end;
    if F.Choice.ItemIndex < 0 then
      F.Choice.ItemIndex := 0;
    if Net <> nil then
    begin
      F.Id := Net.Get('id', int64(0));
      F.Caption := 'Change ' + Net.Get('name', '');
      F.Buttons.OKButton.Caption := 'Save';
      F.NameEdit.Text := Net.Get('name', '');
      F.HostEdit.Text := Net.Get('host', '');
      F.PortEdit.Text := IntToStr(Net.Get('port', 6697));
      F.NickEdit.Text := Net.Get('nick', '');
      F.AltEdit.Text := Net.Get('alt', '');
      F.RealEdit.Text := Net.Get('realname', '');
    end;
    F.ChoiceChange(nil);
    if F.ShowModal = mrOk then
      Result := F.Id;
  finally
    F.Servers.Free;
    F.Net.Free;
    F.Free;
  end;
end;

end.
