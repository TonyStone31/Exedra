unit DeskSettings;

{ The member's settings, as on their profile page of the site: what the
  server keeps (/api/prefs, and read receipts), what this computer keeps,
  and the account's address and password.  Account changes act at once. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, ButtonPanel, fpjson, DeskNet, DeskAccountKeys;

type
  { Told before the sign-in is replaced (True) and after (False), whether
    or not it was: the live connection rests meanwhile. }
  TSignInMoves = procedure(Moving: boolean) of object;

  { What this window changes beside what it saves on the server. }
  TLocalSettings = record
    AutoAway: integer;   // minutes, 0 for never
    Scale: integer;      // the text size in percent
    Notes: boolean;      // notes from the tray
  end;

  TSettingsForm = class(TForm)
    Pages: TPageControl;
    ChatPage, ComputerPage, AccountPage: TTabSheet;
    ChatScroll, ComputerScroll, AccountScroll: TScrollBox;
    ChatContent, ComputerContent, AccountContent: TPanel;
    AwayLabel: TLabel;
    AwayBox: TComboBox;
    MailCheck: TCheckBox;
    MailHint: TLabel;
    ReceiptCheck: TCheckBox;
    ReceiptHint: TLabel;
    PrefsPanel: TPanel;
    NotesCheck: TCheckBox;
    NotesHint: TLabel;
    SizeLabel: TLabel;
    SizeBox: TComboBox;
    AccountHint: TLabel;
    CurrentLabel: TLabel;
    CurrentEdit: TEdit;
    EmailLabel: TLabel;
    EmailEdit: TEdit;
    EmailState: TLabel;
    AddressButton: TButton;
    VerifyButton: TButton;
    RefreshButton: TButton;
    PasswordHint: TLabel;
    PasswordLabel: TLabel;
    PasswordEdit: TEdit;
    RepeatLabel: TLabel;
    RepeatEdit: TEdit;
    PasswordButton: TButton;
    KeysButton: TButton;
    WebHint: TLabel;
    WebButton: TButton;
    StatusLabel: TLabel;
    ButtonPanel1: TButtonPanel;
    procedure FormShow(Sender: TObject);
    procedure AddressButtonClick(Sender: TObject);
    procedure VerifyButtonClick(Sender: TObject);
    procedure RefreshButtonClick(Sender: TObject);
    procedure PasswordButtonClick(Sender: TObject);
    procedure KeysButtonClick(Sender: TObject);
    procedure WebButtonClick(Sender: TObject);
  private
    FCanSavePrefs: boolean;
    Target: TApiTarget;
    KeySetup: TAccountKeySetup;
    Change: TAccountChange;
    OnMoves: TSignInMoves;
    InitialRead, Busy: boolean;
    AwayKept: integer;       // the away time the server had, when it is none of the choices
    ReceiptsKept: boolean;
    MemberName, Wrapped: string;
    HasPassword: boolean;
    PrefNames: TStringList;  // the parts' own yes or no choices, each with its checkbox
    procedure AccountDone(Job: TApiJob);
    procedure VerifyDone(Job: TApiJob);
    procedure KeysDone(Setup: TAccountKeySetup);
    procedure AddressDone(Sender: TAccountChange);
    procedure PasswordDone(Sender: TAccountChange);
    procedure SaveClick(Sender: TObject);
    procedure ReceiptsDone(Job: TApiJob);
    procedure SavePrefs;
    procedure SaveDone(Job: TApiJob);
    function AwayToSave: integer;
    procedure SetBusy(Value: boolean);
    procedure ShowAccount(Me: TJSONObject);
    procedure ShowPrefs(Me: TJSONObject);
    procedure RefreshAccount;
    procedure SetUpKeys(const Password: string);
    procedure WipeEdits;
    procedure Restack(Panel: TPanel);
  public
    destructor Destroy; override;
  end;

{ Shows the settings and saves them on OK; Kept comes back as now set. }
procedure EditSettings(var Kept: TLocalSettings; Moves: TSignInMoves);

implementation

uses
  LCLIntf, HTTPProtocol, DeskKeys, DeskView;

  {$R *.lfm}

const
  { The minutes behind each line of AwayBox. }
  AwayMinutes: array[0..5] of integer = (0, 5, 10, 15, 30, 60);
  { The percent behind each line of SizeBox. }
  Scales: array[0..3] of integer = (90, 100, 115, 135);

procedure TSettingsForm.FormShow(Sender: TObject);
begin
  ReadableHints(Self);
  if Width > Monitor.WorkareaRect.Right - Monitor.WorkareaRect.Left then
    Width := Monitor.WorkareaRect.Right - Monitor.WorkareaRect.Left;
  if Height > Monitor.WorkareaRect.Bottom - Monitor.WorkareaRect.Top then
    Height := Monitor.WorkareaRect.Bottom - Monitor.WorkareaRect.Top;
  if Left < Monitor.WorkareaRect.Left then Left := Monitor.WorkareaRect.Left;
  if Top < Monitor.WorkareaRect.Top then Top := Monitor.WorkareaRect.Top;
  if Left + Width > Monitor.WorkareaRect.Right then Left := Monitor.WorkareaRect.Right - Width;
  if Top + Height > Monitor.WorkareaRect.Bottom then Top := Monitor.WorkareaRect.Bottom - Height;
end;

procedure WipeEdit(Edit: TEdit);
var
  Words: string;
begin
  Words := Edit.Text;
  Edit.Clear;
  WipeText(Words);
end;

procedure TSettingsForm.WipeEdits;
begin
  WipeEdit(CurrentEdit);
  WipeEdit(PasswordEdit);
  WipeEdit(RepeatEdit);
end;

destructor TSettingsForm.Destroy;
begin
  ApiForgetReceiver(Self);
  WipeEdits;
  PrefNames.Free;
  inherited Destroy;
end;

{ A control shown again takes a place by where it last was, not by its
  order on the form; this puts them back in that order. }
procedure TSettingsForm.Restack(Panel: TPanel);
var
  I: integer;
begin
  Panel.DisableAlign;
  try
    for I := 0 to ComponentCount - 1 do
      if (Components[I] is TControl) and (TControl(Components[I]).Parent = Panel) then
        TControl(Components[I]).Top := I * 100;
  finally
    Panel.EnableAlign;
  end;
end;

procedure TSettingsForm.ShowAccount(Me: TJSONObject);
var
  Verified: boolean;
begin
  MemberName := Me.Get('name', '');
  Wrapped := Me.Get('wrapped', '');
  HasPassword := Me.Get('password', False);
  EmailEdit.Text := Me.Get('email', '');
  Verified := Me.Get('verified', False);
  FCanSavePrefs := Verified and not Me.Get('banned', False);
  AddressButton.Visible := Verified;
  VerifyButton.Visible := not Verified;
  RefreshButton.Visible := not Verified;
  if EmailEdit.Text = '' then
    EmailState.Caption := 'No email address.'
  else if Verified then
    EmailState.Caption := 'Email confirmed.'
  else
    EmailState.Caption := 'Email not confirmed. Open the link in the confirmation email, then check again.';
  MailCheck.Enabled := FCanSavePrefs and (EmailEdit.Text <> '');
  AwayBox.Enabled := FCanSavePrefs;
  ReceiptCheck.Enabled := FCanSavePrefs;
  PrefsPanel.Enabled := FCanSavePrefs;
  if EmailEdit.Text <> '' then
    MailHint.Caption := 'To ' + EmailEdit.Text + ', at most one every ' + IntToStr(Me.Get('mail_hours', 6)) + ' hours, and only when something new waits for you.'
  else
    MailHint.Caption := 'Your account has no email address.';
  CurrentLabel.Visible := HasPassword;
  CurrentEdit.Visible := HasPassword;
  KeysButton.Visible := HasPassword and (Wrapped = '');
  if HasPassword then
  begin
    PasswordHint.Caption := 'A new password signs your other devices and apps out.';
    PasswordButton.Caption := 'Change the password';
  end
  else
  begin
    PasswordHint.Caption := 'Set a password to sign in by name and use locked conversations.';
    PasswordButton.Caption := 'Set a password';
  end;
  Restack(AccountContent);
end;

{ The choices as the server has them, read once: a later look at the
  account leaves what was ticked here meanwhile. }
procedure TSettingsForm.ShowPrefs(Me: TJSONObject);
var
  I, Y: integer;
  Pref: TJSONObject;
  Check: TCheckBox;
begin
  MailCheck.Checked := Me.Get('mail_notes', True);
  // a time set elsewhere that is none of the choices here is kept
  // as it is: nothing is picked, and saving sends it back unchanged
  AwayKept := Me.Get('auto_away', 10);
  AwayBox.ItemIndex := -1;
  for I := 0 to High(AwayMinutes) do
    if AwayMinutes[I] = AwayKept then AwayBox.ItemIndex := I;
  // only on a site where each member chooses
  ReceiptCheck.Visible := Me.Find('read_receipts') <> nil;
  ReceiptHint.Visible := ReceiptCheck.Visible;
  ReceiptsKept := Me.Get('read_receipts', False);
  ReceiptCheck.Checked := ReceiptsKept;
  Restack(ChatContent);
  if not (Me.Find('prefs') is TJSONArray) then Exit;
  Y := 0;
  for I := 0 to Me.Arrays['prefs'].Count - 1 do
  begin
    Pref := Me.Arrays['prefs'].Objects[I];
    Check := TCheckBox.Create(Self);
    Check.Caption := Pref.Get('words', '');
    // a long one is cut in a narrow window; the hint has all of it
    Check.Hint := Check.Caption;
    Check.ShowHint := True;
    Check.Checked := Pref.Get('on', False);
    Check.Top := Y;
    Check.Align := alTop;
    Check.BorderSpacing.Left := 16;
    Check.BorderSpacing.Top := 12;
    Check.BorderSpacing.Right := 16;
    Check.Parent := PrefsPanel;
    PrefNames.AddObject(Pref.Get('name', ''), Check);
    Inc(Y, 100);
  end;
end;

procedure TSettingsForm.SetBusy(Value: boolean);
begin
  Busy := Value;
  Pages.Enabled := not Value;
  ButtonPanel1.OKButton.Enabled := not Value;
end;

procedure TSettingsForm.RefreshAccount;
begin
  if not ApiTargetCurrent(Target) then Exit;
  if Token = '' then
  begin
    StatusLabel.Caption := 'You are not signed in, so only the settings under This computer can be changed.';
    Exit;
  end;
  SetBusy(True);
  ApiGetAsync('/api/me', @AccountDone);
end;

procedure TSettingsForm.AccountDone(Job: TApiJob);
var
  Me: TJSONObject;
begin
  if not ApiTargetCurrent(Target) then Exit;
  SetBusy(False);
  try
    Me := Job.ObjectJSON;
    try
      if Me.Get('name', '') = '' then raise Exception.Create('Sign in first.');
      ShowAccount(Me);
      if InitialRead then
        ShowPrefs(Me);
      InitialRead := False;
    finally
      Me.Free;
    end;
  except
    on E: Exception do
      if not ApiErrorHandled(E) then StatusLabel.Caption := E.Message;
  end;
end;

procedure TSettingsForm.VerifyButtonClick(Sender: TObject);
begin
  if Busy or not ApiTargetCurrent(Target) then Exit;
  SetBusy(True);
  ApiPostAsync('/api/verify', ['email', Trim(EmailEdit.Text)], @VerifyDone);
end;

procedure TSettingsForm.VerifyDone(Job: TApiJob);
begin
  if not ApiTargetCurrent(Target) then Exit;
  SetBusy(False);
  if Job.Error <> '' then
  begin
    if not Job.ErrorHandled then StatusLabel.Caption := Job.Error;
    Exit;
  end;
  StatusLabel.Caption := Job.Answer;
  RefreshAccount;
end;

procedure TSettingsForm.RefreshButtonClick(Sender: TObject);
begin
  if Busy then Exit;
  StatusLabel.Caption := 'Your account details are up to date.';
  RefreshAccount;
end;

procedure TSettingsForm.AddressButtonClick(Sender: TObject);
begin
  if Busy or InitialRead or not ApiTargetCurrent(Target) then Exit;
  if HasPassword and (CurrentEdit.Text = '') then
  begin
    StatusLabel.Caption := 'Type your current password first.';
    CurrentEdit.SetFocus;
    Exit;
  end;
  SetBusy(True);
  StatusLabel.Caption := 'Changing the address...';
  Change.Free;
  Change := TAccountChange.Create(Self);
  Change.ChangeEmail(Target, MemberName, CurrentEdit.Text, Trim(EmailEdit.Text), @AddressDone);
end;

procedure TSettingsForm.AddressDone(Sender: TAccountChange);
begin
  if not ApiTargetCurrent(Target) then Exit;
  SetBusy(False);
  if Sender.Error <> '' then
  begin
    StatusLabel.Caption := Sender.Error;
    Exit;
  end;
  WipeEdits;
  StatusLabel.Caption := Sender.Answer;
  RefreshAccount;
end;

procedure TSettingsForm.SetUpKeys(const Password: string);
begin
  SetBusy(True);
  StatusLabel.Caption := 'Setting up the key...';
  KeySetup.Free;
  KeySetup := TAccountKeySetup.Create(Self);
  KeySetup.Start(Target, MemberName, Password, @KeysDone);
end;

procedure TSettingsForm.KeysButtonClick(Sender: TObject);
begin
  if Busy or InitialRead or not ApiTargetCurrent(Target) then Exit;
  SetUpKeys(CurrentEdit.Text);
end;

{ What only the website does: the member's own profile page there. }
procedure TSettingsForm.WebButtonClick(Sender: TObject);
begin
  if InitialRead or not ApiTargetCurrent(Target) then Exit;
  if not OpenURL(Server + '/u/' + HTTPEncode(MemberName)) then
    StatusLabel.Caption := 'The browser could not be opened.';
end;

procedure TSettingsForm.PasswordButtonClick(Sender: TObject);
begin
  if Busy or InitialRead or not ApiTargetCurrent(Target) then Exit;
  if HasPassword and (CurrentEdit.Text = '') then
  begin
    StatusLabel.Caption := 'Type your current password first.';
    CurrentEdit.SetFocus;
  end
  else if Length(UTF8Decode(PasswordEdit.Text)) < 8 then
    StatusLabel.Caption := 'A password needs 8 characters or more.'
  else if PasswordEdit.Text <> RepeatEdit.Text then
    StatusLabel.Caption := 'The passwords do not match.'
  else if not HasPassword then
    SetUpKeys(PasswordEdit.Text)
  else
  begin
    SetBusy(True);
    StatusLabel.Caption := 'Changing the password...';
    Change.Free;
    Change := TAccountChange.Create(Self);
    if Assigned(OnMoves) then OnMoves(True);
    Change.ChangePassword(Target, MemberName, CurrentEdit.Text, PasswordEdit.Text, Wrapped, @PasswordDone);
  end;
end;

procedure TSettingsForm.PasswordDone(Sender: TAccountChange);
begin
  if not ApiTargetCurrent(Target) then Exit;
  SetBusy(False);
  if Sender.NewToken <> '' then
  begin
    Token := Sender.NewToken;
    Target := ApiTarget;
    WipeBytes(MyKey);
    MyKey := Sender.TakeKey;
  end;
  if Assigned(OnMoves) then OnMoves(False);
  if Sender.Error <> '' then
  begin
    StatusLabel.Caption := Sender.Error;
    Exit;
  end;
  WipeEdits;
  StatusLabel.Caption := 'Your password is changed. Your other devices and apps are signed out.';
  RefreshAccount;
end;

procedure TSettingsForm.KeysDone(Setup: TAccountKeySetup);
begin
  if not ApiTargetCurrent(Target) then Exit;
  SetBusy(False);
  if Setup.Error <> '' then
  begin
    StatusLabel.Caption := Setup.Error;
    Exit;
  end;
  WipeBytes(MyKey);
  MyKey := Setup.TakeKey;
  WipeEdits;
  StatusLabel.Caption := 'The key is ready for locked conversations.';
  RefreshAccount;
end;

procedure TSettingsForm.SaveClick(Sender: TObject);
begin
  if Busy or not ApiTargetCurrent(Target) then Exit;
  // nothing read from the server, nothing to send back to it
  if InitialRead or not FCanSavePrefs then
  begin
    ModalResult := mrOk;
    Exit;
  end;
  SetBusy(True);
  if ReceiptCheck.Visible and (ReceiptCheck.Checked <> ReceiptsKept) then
    ApiPostAsync('/api/dm/receipts', ['on', IntToStr(Ord(ReceiptCheck.Checked))], @ReceiptsDone)
  else
    SavePrefs;
end;

procedure TSettingsForm.ReceiptsDone(Job: TApiJob);
begin
  if not ApiTargetCurrent(Target) then Exit;
  if Job.Error <> '' then
  begin
    SaveDone(Job);
    Exit;
  end;
  ReceiptsKept := ReceiptCheck.Checked;
  SavePrefs;
end;

procedure TSettingsForm.SavePrefs;
var
  Fields: array of string;
  I: integer;
begin
  SetLength(Fields, 4 + 2 * PrefNames.Count);
  Fields[0] := 'mail_notes';
  Fields[1] := IntToStr(Ord(MailCheck.Checked));
  Fields[2] := 'auto_away';
  Fields[3] := IntToStr(AwayToSave);
  for I := 0 to PrefNames.Count - 1 do
  begin
    Fields[4 + 2 * I] := PrefNames[I];
    Fields[5 + 2 * I] := IntToStr(Ord(TCheckBox(PrefNames.Objects[I]).Checked));
  end;
  ApiPostAsync('/api/prefs', Fields, @SaveDone);
end;

{ The away time to save: the one picked, or the one the server had when
  none of the choices is it. }
function TSettingsForm.AwayToSave: integer;
begin
  if AwayBox.ItemIndex >= 0 then
    Result := AwayMinutes[AwayBox.ItemIndex]
  else
    Result := AwayKept;
end;

procedure TSettingsForm.SaveDone(Job: TApiJob);
begin
  if not ApiTargetCurrent(Target) then Exit;
  SetBusy(False);
  if Job.Error = '' then ModalResult := mrOk
  else if not Job.ErrorHandled then StatusLabel.Caption := Job.Error;
end;

procedure EditSettings(var Kept: TLocalSettings; Moves: TSignInMoves);
var
  F: TSettingsForm;
  I: integer;
begin
  F := TSettingsForm.Create(Application);
  try
    F.PrefNames := TStringList.Create;
    F.OnMoves := Moves;
    F.Target := ApiTarget;
    F.InitialRead := True;
    F.AwayKept := Kept.AutoAway;
    F.NotesCheck.Checked := Kept.Notes;
    F.SizeBox.ItemIndex := 1;
    for I := 0 to High(Scales) do
      if Scales[I] = Kept.Scale then F.SizeBox.ItemIndex := I;
    F.ButtonPanel1.OKButton.ModalResult := mrNone;
    F.ButtonPanel1.OKButton.OnClick := @F.SaveClick;
    F.RefreshAccount;
    if (F.ShowModal = mrOk) and ApiTargetCurrent(F.Target) then
    begin
      Kept.Scale := Scales[F.SizeBox.ItemIndex];
      Kept.Notes := F.NotesCheck.Checked;
      if F.FCanSavePrefs then Kept.AutoAway := F.AwayToSave;
    end;
  finally
    F.Free;
  end;
end;

end.
