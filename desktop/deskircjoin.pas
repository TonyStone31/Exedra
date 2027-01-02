unit DeskIrcJoin;

{ Asks for a channel to join on a network of My IRC. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ButtonPanel, DeskNet;

type
  TIrcJoinForm = class(TForm)
    Body: TPanel;
    NameLabel, KeyLabel, Wrong: TLabel;
    NameEdit, KeyEdit: TEdit;
    Buttons: TButtonPanel;
    procedure FormShow(Sender: TObject);
    procedure SendClick(Sender: TObject);
  private
    Target: TApiTarget;
    Window, Opened: int64;
    procedure Sent(Job: TApiJob);
  public
    destructor Destroy; override;
  end;

{ Joins through Window, the network's own.  Returns the window to open, 0
  when there is none yet or nothing was sent. }
function JoinChannel(Window: int64; const Network: string): int64;

implementation

{$R *.lfm}

destructor TIrcJoinForm.Destroy;
begin
  ApiForgetReceiver(Self);
  inherited Destroy;
end;

procedure TIrcJoinForm.FormShow(Sender: TObject);
begin
  NameEdit.SelStart := Length(NameEdit.Text);
  NameEdit.SelLength := 0;
end;

procedure TIrcJoinForm.SendClick(Sender: TObject);
var
  Channel, Key: string;
begin
  if not ApiTargetCurrent(Target) then
    Exit;
  Channel := Trim(NameEdit.Text);
  Key := Trim(KeyEdit.Text);
  if (Channel <> '') and not (Channel[1] in ['#', '&', '+', '!']) then
    Channel := '#' + Channel;
  if (Length(Channel) < 2) or (Channel.IndexOfAny([' ', ',', #9]) >= 0) then
  begin
    Wrong.Caption := 'A channel''s name is one word, such as #pascal.';
    Wrong.Visible := True;
    Exit;
  end;
  Buttons.OKButton.Enabled := False;
  ApiPostAsync('/api/myirc/say', ['buffer', IntToStr(Window), 'text', Trim('/join ' + Channel + ' ' + Key)], @Sent);
end;

procedure TIrcJoinForm.Sent(Job: TApiJob);
begin
  Buttons.OKButton.Enabled := True;
  if Job.Error <> '' then
  begin
    Wrong.Caption := Job.Error;
    Wrong.Visible := True;
    Exit;
  end;
  with Job.ObjectJSON do
  try
    Opened := Get('open', int64(0));
  finally
    Free;
  end;
  ModalResult := mrOk;
end;

function JoinChannel(Window: int64; const Network: string): int64;
var
  F: TIrcJoinForm;
begin
  Result := 0;
  F := TIrcJoinForm.Create(Application);
  try
    F.Buttons.OKButton.ModalResult := mrNone;
    F.Caption := 'Join a channel on ' + Network;
    F.Target := ApiTarget;
    F.Window := Window;
    F.NameEdit.Text := '#';
    if F.ShowModal = mrOk then
      Result := F.Opened;
  finally
    F.Free;
  end;
end;

end.
