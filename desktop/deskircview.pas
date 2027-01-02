unit DeskIrcView;

{ My IRC: one window of it, a network's own, a channel or a conversation,
  with its lines, its people and the box to write in (docs/API.md, My IRC).
  What the lines mean and how they look is in DeskIrc; the list of windows
  is drawn by the main form from Data. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Menus, Types, fpjson, Toast, InkMemo, InkLabel, InkListBox, DeskNet, DeskIrc, DeskFind, DeskRoomList;

type
  // The frame stays editable with the installed list-box component.
  TInkListBox = class(TDeskPeople);

  TIrcNotice = procedure(const Title, Words: string; Window: int64) of object;
  TIrcAsk = function: boolean of object;

  TIrcFrame = class(TFrame)
    HeadPanel: TPanel;
    Header: TInkLabel;
    SearchEdit: TEdit;
    HeaderRule: TShape;
    ComposerPanel: TPanel;
    SendButton: TButton;
    Composer: TMemo;
    HintPanel: TPanel;
    HintLabel: TLabel;
    HintButton, LaterButton: TButton;
    FindPane: TFindFrame;
    People: TInkListBox;
    PeopleSplitter: TSplitter;
    Lines: TInkMemo;
    DownButton: TButton;
    NoticeToast: TToast;
    WindowMenu, PersonMenu, LineMenu: TPopupMenu;
    ReadTimer, PeopleTimer, ListTimer, DrawTimer: TTimer;
    procedure FrameResize(Sender: TObject);
    procedure SplitterPaint(Sender: TObject);
    procedure HeaderLinkClick(Sender: TObject; const LinkName: string);
    procedure SearchEditKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure SendButtonClick(Sender: TObject);
    procedure ComposerChange(Sender: TObject);
    procedure ComposerKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure HintButtonClick(Sender: TObject);
    procedure LaterButtonClick(Sender: TObject);
    procedure PeopleContextPopup(Sender: TObject; MousePos: TPoint; var Handled: boolean);
    procedure LinesLinkClick(Sender: TObject; LineIndex: integer; const LinkName: string);
    procedure LinesScroll(Sender: TObject);
    procedure LinesResize(Sender: TObject);
    procedure LinesKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure DownButtonClick(Sender: TObject);
    procedure LineMenuPopup(Sender: TObject);
    procedure ReadTimerTimer(Sender: TObject);
    procedure PeopleTimerTimer(Sender: TObject);
    procedure ListTimerTimer(Sender: TObject);
    procedure DrawTimerTimer(Sender: TObject);
  private
  type
    THint = (hkNone, hkConnect, hkJoin, hkKeep, hkHow);
    TWindowDo = (wdConnect, wdDisconnect, wdKeep, wdForget, wdJoin, wdChange, wdTopic, wdBans, wdMute, wdUnmute, wdReactOn, wdReactOff, wdClear, wdLeave, wdDelete);
    TPersonDo = (pdWrite, pdMessage, pdWhois, pdOp, pdDeop, pdVoice, pdDevoice, pdKick, pdBan, pdIgnore, pdMyVoice, pdMyOp, pdMyDeop);
  private
    FAllowed: boolean;
    FWindow: int64;
    FData: TJSONObject;
    FNotes: TStrings;
    FPeopleOn, FNarrow: boolean;
    FMemberName, FTrouble: string;
    FOnChange, FOnShowList: TNotifyEvent;
    FOnNotice: TIrcNotice;
    FOnLooking: TIrcAsk;
    Page: TIrcPage;
    Drawn: TStringList;       // the entries of Lines as they were put in
    DrawnIds: array of int64; // and the line each begins with
    Generation: integer;      // counts the windows shown: an answer for another one is dropped
    ListSerial: integer;
    Reading, LoadingOlder, Catching, CatchAgain, Drawing: boolean;
    Pinned: boolean;          // the newest line is in sight
    Below: integer;           // talk that came under what is in sight
    GapFrom: int64;           // lines after this one may be missing; -1 for none
    LastRead: int64;
    WantOpen: int64;          // opened once the list has it
    Drafts, Sent: TStringList;
    SentAt: integer;          // where the arrow keys are in what was sent, -1 for one's own text
    Typed: string;
    Sending: boolean;
    PeopleList: TJSONArray;
    PeopleNames: TStringList;
    Fits: TStringList;        // what Tab goes through
    FitAt, FitStart: integer;
    FitText: string;
    Completing: boolean;
    Hint_: THint;
    MenuWindow: int64;
    PersonNick, LineText: string;
    BoxText: string;        // the box as it was when Enter sent it
    MenuLine: int64;
    FlashId: int64;
    Sought: int64;            // a line found further back: older ones are read until it is here
    function Current(out Net: TJSONObject): TJSONObject;
    function Looking: boolean;
    procedure Post(const What: string; const Fields: array of string);
    procedure PostDone(Job: TApiJob);
    procedure ListDone(Job: TApiJob);
    procedure LinesDone(Job: TApiJob);
    procedure OlderDone(Job: TApiJob);
    procedure CaughtUp(Job: TApiJob);
    procedure PeopleDone(Job: TApiJob);
    procedure SayDone(Job: TApiJob);
    procedure SayTo(Id: int64; const Words: string; Typed_: boolean = False; Stay: boolean = False);
    procedure Changed;
    procedure Draw;
    procedure DrawHeader;
    procedure DrawHint;
    procedure DrawPeople;
    procedure OpenPerson(const Nick: string);
    procedure DrawDown;
    procedure Empty;
    procedure Fill;
    procedure LoadOlder;
    procedure CatchUp;
    procedure AskPeople;
    procedure PeopleSoon;
    procedure KeepDraft;
    procedure PutWords(const Words: string);
    function Recall(Step: integer): boolean;
    function Complete(Step: integer): boolean;
    function RankOf(const Nick: string): string;
    procedure Put(Menu: TMenuItem; const Words: string; Work: TNotifyEvent; Tag_: integer);
    procedure FillPerson(Menu: TMenuItem; const Nick: string; Own: boolean);
    procedure PersonClick(Sender: TObject);
    procedure WindowClick(Sender: TObject);
    procedure ReactClick(Sender: TObject);
    procedure CopyClick(Sender: TObject);
    procedure PopPerson(const Nick: string; Own: boolean);
    procedure GoToLine(Id: int64);
    procedure Found(const Room, Link: string);
    procedure FindClosed(Sender: TObject);
    procedure ShowCommands;
    procedure SetPeopleOn(Value: boolean);
    procedure SetNarrow(Value: boolean);
    procedure SetTrouble(const Value: string);
    procedure Arrange;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { Whether the member may use it; the list is read when they may. }
    procedure Start(MayUse: boolean; const MemberName: string);
    { Everything of the account forgotten. }
    procedure Reset;
    { The window Id, or a good one to begin with for 0. }
    procedure Open(Id: int64);
    procedure LoadList;
    procedure Ring(Note: TJSONObject);
    procedure LiveLost;
    procedure LiveBack;
    { Without a live connection, what came meanwhile is asked for. }
    procedure Tick;
    { The member looks at it again. }
    procedure Seen;
    procedure PopWindowMenu(Id: int64; X, Y: integer);
    procedure AddNetwork;
    procedure JoinOn(Id: int64);
    procedure Search;
    procedure Retheme;
    procedure FocusComposer;
    function Title: string;
    property Allowed: boolean read FAllowed;
    property Window: int64 read FWindow;
    property Data: TJSONObject read FData;
    { What the reader folded or put aside, kept by the main form. }
    property Notes: TStrings read FNotes write FNotes;
    property PeopleOn: boolean read FPeopleOn write SetPeopleOn;
    property Narrow: boolean read FNarrow write SetNarrow;
    { Why the site cannot be reached, '' when it can. }
    property Trouble: string read FTrouble write SetTrouble;
    property OnChange: TNotifyEvent read FOnChange write FOnChange;
    property OnShowList: TNotifyEvent read FOnShowList write FOnShowList;
    property OnNotice: TIrcNotice read FOnNotice write FOnNotice;
    property OnLooking: TIrcAsk read FOnLooking write FOnLooking;
  end;

implementation

uses
  Graphics, Math, LCLType, LCLIntf, LazUTF8, Dialogs, Clipbrd, InkMarkdown, DeskContent, DeskView, DeskLive, DeskIrcNet, DeskIrcJoin, DeskIrcBans;

  {$R *.lfm}

const
  PageSize = 100;
  AtOnce = 200;
  KeepLines = 1500;
  KeepAfter = 500;
  MostSent = 50;
  MostSought = 4000;

constructor TIrcFrame.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Page := TIrcPage.Create;
  Drawn := TStringList.Create;
  Drafts := TStringList.Create;
  Sent := TStringList.Create;
  PeopleNames := TStringList.Create;
  People.Names := PeopleNames;
  People.OnOpenName := @OpenPerson;
  Fits := TStringList.Create;
  PeopleList := TJSONArray.Create;
  Pinned := True;
  GapFrom := -1;
  SentAt := -1;
  FPeopleOn := True;
  FindPane.OnPick := @Found;
  FindPane.OnClose := @FindClosed;
end;

destructor TIrcFrame.Destroy;
begin
  ApiForgetReceiver(Self);
  PeopleList.Free;
  Fits.Free;
  PeopleNames.Free;
  Sent.Free;
  Drafts.Free;
  Drawn.Free;
  Page.Free;
  FData.Free;
  inherited Destroy;
end;

function TIrcFrame.Current(out Net: TJSONObject): TJSONObject;
begin
  Net := nil;
  Result := nil;
  if FWindow <> 0 then
    Result := FindBuffer(FData, FWindow, Net);
end;

function TIrcFrame.Looking: boolean;
begin
  Result := Visible and Assigned(FOnLooking) and FOnLooking();
end;

procedure TIrcFrame.Changed;
begin
  if Assigned(FOnChange) then
    FOnChange(Self);
end;

function TIrcFrame.Title: string;
var
  Net, B: TJSONObject;
begin
  Result := 'My IRC';
  B := Current(Net);
  if B = nil then
    Exit;
  Result := IrcPlain(B.Get('name', ''));
  if B.Get('kind', '') = 'server' then
    Result := IrcPlain(Net.Get('name', ''));
end;

{ -------------------------------------------------------- the list }

procedure TIrcFrame.Start(MayUse: boolean; const MemberName: string);
begin
  FMemberName := MemberName;
  if not MayUse then
  begin
    if FAllowed then
      Reset;
    Exit;
  end;
  FAllowed := True;
  LoadList;
end;

procedure TIrcFrame.Reset;
begin
  FAllowed := False;
  ApiForgetReceiver(Self);
  ReadTimer.Enabled := False;
  PeopleTimer.Enabled := False;
  ListTimer.Enabled := False;
  DrawTimer.Enabled := False;
  Inc(Generation);
  FWindow := 0;
  WantOpen := 0;
  FreeAndNil(FData);
  Page.Clear;
  Drawn.Clear;
  DrawnIds := nil;
  Drafts.Clear;
  Sent.Clear;
  PeopleList.Clear;
  PeopleNames.Clear;
  Fits.Clear;
  People.Html.Clear;
  People.HtmlChanged;
  Lines.Clear;
  Composer.Clear;
  SearchEdit.Clear;
  Header.Caption := '';
  Reading := False;
  LoadingOlder := False;
  Catching := False;
  CatchAgain := False;
  Sending := False;
  GapFrom := -1;
  FindPane.Clear;
  FindPane.Visible := False;
end;

procedure TIrcFrame.LoadList;
begin
  ListTimer.Enabled := False;
  if not FAllowed then
    Exit;
  Inc(ListSerial);
  ApiGetAsync('/api/myirc', @ListDone, ListSerial, 'irc-list');
end;

procedure TIrcFrame.ListTimerTimer(Sender: TObject);
begin
  LoadList;
end;

procedure TIrcFrame.ListDone(Job: TApiJob);
var
  Net, B: TJSONObject;
  Wanted: int64;
begin
  if Job.Tag <> ListSerial then
    Exit;
  if Job.Error <> '' then
  begin
    // switched off, or no longer for this member
    if Job.Status = 403 then
    begin
      Reset;
      Changed;
    end;
    Exit;
  end;
  FData.Free;
  FData := Job.ObjectJSON;
  Wanted := WantOpen;
  if (Wanted <> 0) and (FindBuffer(FData, Wanted, Net) <> nil) then
  begin
    WantOpen := 0;
    if Visible then
    begin
      Open(Wanted);
      Exit;
    end;
  end;
  if (FWindow <> 0) and (FindBuffer(FData, FWindow, Net) = nil) then
  begin
    FWindow := 0;
    Inc(Generation);
  end;
  if Visible and (FWindow = 0) then
    Open(0)
  else
  begin
    B := Current(Net);
    if (B <> nil) and Looking then
    begin
      // read here already, whatever the answer on its way still said
      B.Integers['unread'] := 0;
      B.Integers['mentions'] := 0;
    end;
    if Net <> nil then
      Page.Me := Net.Get('me', '');
    // who is in a channel the member left is not known any more
    if (B <> nil) and not B.Get('joined', True) and (PeopleList.Count > 0) then
    begin
      PeopleList.Clear;
      Page.SetPeople(nil);
      DrawPeople;
      Draw;
    end;
    DrawHeader;
    DrawHint;
    Arrange;
  end;
  Changed;
end;

procedure TIrcFrame.Post(const What: string; const Fields: array of string);
begin
  ApiPostAsync('/api/myirc/' + What, Fields, @PostDone);
end;

procedure TIrcFrame.PostDone(Job: TApiJob);
begin
  if (Job.Error <> '') and not Job.ErrorHandled then
    NoticeToast.Show(Job.Error)
  else if Job.Path = '/api/myirc/login/keep' then
    NoticeToast.Show('Your certificate was sent to NickServ. Its answer is in the NickServ or server window.')
  else if Job.Path = '/api/myirc/clear' then
    Open(FWindow);
  LoadList;
end;

{ ------------------------------------------------------ one window }

procedure TIrcFrame.Empty;
begin
  Inc(Generation);
  FWindow := 0;
  Page.Clear;
  Drawn.Clear;
  DrawnIds := nil;
  Lines.Clear;
  PeopleList.Clear;
  if IrcList(FData, 'servers').Count + Ord(FData.Get('any_server', False)) = 0 then
    Lines.AppendBlock(EmptyHtml('The people running this site have not listed any IRC network yet.'), itfHTML)
  else
    Lines.AppendBlock('<div class="empty"><p>Your own IRC client on this site. It stays connected while you are away and keeps what was said, and only you see it.</p>' +
      '<p>Your IRC password is not stored.</p><p><a href="net:new">Add a network</a></p></div>', itfHTML);
  DrawHeader;
  DrawHint;
  Arrange;
end;

procedure TIrcFrame.Open(Id: int64);
var
  Net, B, Any: TJSONObject;
  N, Item: TJSONEnum;
begin
  if not FAllowed then
    Exit;
  if FData = nil then
  begin
    WantOpen := Id;
    LoadList;
    Exit;
  end;
  KeepDraft;
  if Id = 0 then
    Id := FWindow;
  if (Id <> 0) and (FindBuffer(FData, Id, Net) = nil) then
    Id := 0;
  if Id = 0 then
  begin
    // one with something for the member, else a channel, else a network's own
    Any := nil;
    for N in IrcList(FData, 'networks') do
      for Item in IrcList(TJSONObject(N.Value), 'buffers') do
      begin
        B := TJSONObject(Item.Value);
        if (Any = nil) or ((IrcForMe(B) > 0) and (IrcForMe(Any) = 0)) or ((B.Get('kind', '') = 'channel') and (Any.Get('kind', '') <> 'channel') and (IrcForMe(Any) = 0)) then
          Any := B;
      end;
    if Any <> nil then
      Id := Any.Get('id', int64(0));
  end;
  if Id = 0 then
  begin
    Empty;
    Changed;
    Exit;
  end;
  if (Id <> FWindow) and FindPane.Visible then
    FindClosed(nil);
  Inc(Generation);
  FWindow := Id;
  B := Current(Net);
  Page.Clear;
  Page.Me := Net.Get('me', '');
  Page.Alone := B.Get('kind', '') = 'query';
  if B.Get('unread', 0) > 0 then
    Page.NewAfter := B.Get('read', int64(0));
  LastRead := B.Get('read', int64(0));
  Drawn.Clear;
  DrawnIds := nil;
  Lines.Clear;
  PeopleList.Clear;
  Pinned := True;
  Below := 0;
  GapFrom := -1;
  FlashId := 0;
  Sought := 0;
  Reading := True;
  LoadingOlder := False;
  Catching := False;
  CatchAgain := False;
  PeopleTimer.Enabled := False;
  SearchEdit.Clear;
  DrawHeader;
  DrawHint;
  DrawPeople;
  DrawDown;
  Arrange;
  SentAt := -1;
  PutWords(StringReplace(Drafts.Values[IntToStr(FWindow)], #1, LineEnding, [rfReplaceAll]));
  ApiGetAsync('/api/myirc/lines?' + Query(['buffer', IntToStr(FWindow), 'limit', IntToStr(PageSize)]), @LinesDone, Generation);
  AskPeople;
  Changed;
end;

procedure TIrcFrame.LinesDone(Job: TApiJob);
var
  Answer: TJSONObject;
begin
  if Job.Tag <> Generation then
    Exit;
  Reading := False;
  if Job.Error <> '' then
  begin
    if not Job.ErrorHandled then
      Lines.AppendBlock('<div class="empty"><p>The lines could not be loaded: ' + Escape(Job.Error) + '</p><p><a href="again:">Try again</a></p></div>', itfHTML);
    Exit;
  end;
  Answer := Job.ObjectJSON;
  try
    Page.Add(IrcList(Answer, 'lines'));
    Page.More := Answer.Get('more', False);
  finally
    Answer.Free;
  end;
  Draw;
  Lines.ScrollTo(MaxInt);
  Seen;
  Fill;
end;

{ Lines made the same as Page: what did not change stays as it is, so the
  reader keeps their place and only what is new is laid out. }
procedure TIrcFrame.Draw;
var
  Entries: TIrcEntries;
  Fresh: TStringList;
  I, Same, Tail, Old, New: integer;
  Html: string;

  function Band(Index: integer): TColor;
  begin
    Result := clNone;
    if (FlashId <> 0) and (Entries[Index].LineId = FlashId) then
      Result := Mix(Lines.Color, clHighlight, 0.3);
  end;

begin
  if FWindow = 0 then
    Exit;
  Entries := Page.Entries;
  Fresh := TStringList.Create;
  Drawing := True;
  try
    for I := 0 to High(Entries) do
    begin
      Html := '';
      if Entries[I].StartsDay then
        Html := DayHtml(Page.Find(Entries[I].LineId));
      if Entries[I].StartsNew then
        Html := Html + NewMessagesHtml;
      Fresh.AddObject(Html + Entries[I].Html, TObject(PtrInt(Band(I))));
    end;
    Same := 0;
    while (Same < Fresh.Count) and (Same < Drawn.Count) and (Fresh[Same] = Drawn[Same]) and (Fresh.Objects[Same] = Drawn.Objects[Same]) do
      Inc(Same);
    Tail := 0;
    while (Tail < Fresh.Count - Same) and (Tail < Drawn.Count - Same) and (Fresh[Fresh.Count - 1 - Tail] = Drawn[Drawn.Count - 1 - Tail]) and
      (Fresh.Objects[Fresh.Count - 1 - Tail] = Drawn.Objects[Drawn.Count - 1 - Tail]) do
      Inc(Tail);
    Old := Drawn.Count - Tail;
    New := Fresh.Count - Tail;
    Lines.BeginUpdate;
    try
      if (Drawn.Count = 0) and (Lines.Count > 0) then
        Lines.Clear;
      for I := Old - 1 downto Max(Same, New) do
        Lines.DeleteBlock(I);
      for I := Same to New - 1 do
        if I < Old then
          Lines.ReplaceBlock(I, Fresh[I], itfHTML, Band(I))
        else if I < Lines.Count then
          Lines.InsertBlock(I, Fresh[I], itfHTML, Band(I))
        else
          Lines.AppendBlock(Fresh[I], itfHTML, Band(I));
      if (Fresh.Count = 0) and (Lines.Count = 0) and not Reading then
        Lines.AppendBlock(EmptyHtml('Nothing here yet.'), itfHTML);
    finally
      Lines.EndUpdate;
    end;
    Drawn.Assign(Fresh);
    SetLength(DrawnIds, Length(Entries));
    for I := 0 to High(Entries) do
      DrawnIds[I] := Entries[I].LineId;
  finally
    Drawing := False;
    Fresh.Free;
  end;
  if Pinned then
    Lines.ScrollTo(MaxInt);
  DrawDown;
end;

procedure TIrcFrame.DrawDown;
begin
  DownButton.Visible := not Pinned and (FWindow <> 0) and not Reading;
  if Below = 1 then
    DownButton.Caption := '1 new message'
  else if Below > 1 then
    DownButton.Caption := IntToStr(Below) + ' new messages'
  else
    DownButton.Caption := 'To the newest';
  DownButton.Left := Lines.Left + (Lines.Width - DownButton.Width) div 2;
  DownButton.Top := Lines.Top + Lines.Height - DownButton.Height - Scale96ToFont(10);
  if DownButton.Visible then
    DownButton.BringToFront;
end;

procedure TIrcFrame.Fill;
begin
  // too few lines to scroll leave no way to ask for older ones
  if (FWindow <> 0) and Page.More and (Lines.ClientHeight > 0) and (Lines.ContentHeight <= Lines.ClientHeight) and (Page.Count < 4 * KeepLines) then
    LoadOlder;
end;

procedure TIrcFrame.LoadOlder;
var
  Size: integer;
begin
  Size := PageSize;
  if Sought <> 0 then
    Size := AtOnce;
  if Reading or LoadingOlder or not Page.More or (Page.Count = 0) then
    Exit;
  LoadingOlder := True;
  ApiGetAsync('/api/myirc/lines?' + Query(['buffer', IntToStr(FWindow), 'before', IntToStr(Page.FirstId), 'limit', IntToStr(Size)]), @OlderDone, Generation);
end;

procedure TIrcFrame.OlderDone(Job: TApiJob);
var
  Answer: TJSONObject;
  Before: integer;
begin
  if Job.Tag <> Generation then
    Exit;
  LoadingOlder := False;
  if Job.Error <> '' then
  begin
    Sought := 0;
    Exit;
  end;
  Before := Page.Count;
  Answer := Job.ObjectJSON;
  try
    Page.Add(IrcList(Answer, 'lines'));
    Page.More := Answer.Get('more', False) and (Page.Count > Before);
  finally
    Answer.Free;
  end;
  if Sought <> 0 then
    GoToLine(Sought)
  else
  begin
    Draw;
    Fill;
  end;
end;

procedure TIrcFrame.CatchUp;
begin
  if (FWindow = 0) or Reading then
    Exit;
  if GapFrom < 0 then
    GapFrom := Page.LastId;
  if Catching then
  begin
    CatchAgain := True;
    Exit;
  end;
  Catching := True;
  ApiGetAsync('/api/myirc/lines?' + Query(['buffer', IntToStr(FWindow), 'after', IntToStr(GapFrom), 'limit', IntToStr(AtOnce)]), @CaughtUp, Generation);
end;

procedure TIrcFrame.CaughtUp(Job: TApiJob);
var
  Answer: TJSONObject;
  List: TJSONArray;
  Talk: integer;
  Again: boolean;
begin
  if Job.Tag <> Generation then
    Exit;
  Catching := False;
  // the next tick asks again
  if Job.Error <> '' then
    Exit;
  Answer := Job.ObjectJSON;
  try
    List := IrcList(Answer, 'lines');
    Talk := Page.Add(List);
    Again := Answer.Get('more', False) or CatchAgain;
    if List.Count > 0 then
      GapFrom := Max(GapFrom, List.Objects[List.Count - 1].Get('id', int64(0)))
    else if not CatchAgain then
      Again := False;
  finally
    Answer.Free;
  end;
  CatchAgain := False;
  if Talk > 0 then
  begin
    if not Pinned then
      Inc(Below, Talk);
  end;
  Draw;
  Seen;
  if Again then
    CatchUp
  else
    GapFrom := -1;
end;

procedure TIrcFrame.LiveLost;
begin
  if (FWindow <> 0) and (GapFrom < 0) then
    GapFrom := Page.LastId;
end;

procedure TIrcFrame.LiveBack;
begin
  if not FAllowed then
    Exit;
  LoadList;
  CatchUp;
  AskPeople;
end;

procedure TIrcFrame.Tick;
begin
  if FAllowed and (LiveId = '') then
    LiveBack;
end;

procedure TIrcFrame.Ring(Note: TJSONObject);
var
  What, Nick, Called: string;
  Net, B, L: TJSONObject;
  Id: int64;
  Was, News: integer;
  List: TJSONArray;
begin
  if not FAllowed then
    Exit;
  What := Note.Get('do', '');
  Id := Note.Get('buffer', int64(0));
  if What = 'list' then
    ListTimer.Enabled := True
  else if What = 'people' then
  begin
    if Id = FWindow then
      PeopleSoon;
  end
  else if (What = 'line') and (Note.Find('line') is TJSONObject) then
  begin
    L := Note.Objects['line'];
    B := FindBuffer(FData, Id, Net);
    if B = nil then
    begin
      ListTimer.Enabled := True;
      Exit;
    end;
    Was := IrcForMe(B);
    News := Was;
    B.Integers['unread'] := Note.Get('unread', 0);
    B.Integers['mentions'] := Note.Get('mentions', 0);
    News := IrcForMe(B) - News;
    if Id = FWindow then
    begin
      List := TJSONArray.Create;
      try
        List.Add(L.Clone);
        Was := Page.Add(List);
        if (Was > 0) and not Pinned then
          Inc(Below, Was);
        // unread begins where nobody looked any more
        if (Was > 0) and not Looking and (Page.NewAfter = 0) then
          Page.NewAfter := LastRead;
      finally
        List.Free;
      end;
      // drawn a moment later, a burst all at once
      DrawTimer.Enabled := True;
      if L.Get('kind', '') = 'whois' then
        Pinned := True;
      if Looking then
      begin
        B.Integers['unread'] := 0;
        B.Integers['mentions'] := 0;
      end;
    end;
    if (News > 0) and not L.Get('self', False) and not Looking and Assigned(FOnNotice) then
    begin
      Nick := IrcPlain(L.Get('nick', ''));
      Called := IrcPlain(B.Get('name', ''));
      if B.Get('kind', '') = 'query' then
        FOnNotice('Private message on ' + IrcPlain(Net.Get('name', '')), 'From ' + Nick + '.', Id)
      else if L.Get('kind', '') = 'kick' then
        FOnNotice('My IRC', Nick + ' removed you from ' + Called + '.', Id)
      else if B.Get('kind', '') = 'server' then
        FOnNotice('My IRC', Nick + ' ' + IrcPlain(L.Get('text', '')), Id)
      else
        FOnNotice('My IRC', Nick + ' mentioned you in ' + Called + '.', Id);
    end;
    Changed;
  end;
end;

procedure TIrcFrame.DrawTimerTimer(Sender: TObject);
begin
  DrawTimer.Enabled := False;
  if Reading then
    Exit;
  if Pinned then
    Page.Trim(KeepLines, KeepAfter);
  Draw;
  Seen;
end;

procedure TIrcFrame.Seen;
begin
  if Looking and (FWindow <> 0) and not Reading then
    ReadTimer.Enabled := True;
end;

procedure TIrcFrame.ReadTimerTimer(Sender: TObject);
var
  Net, B: TJSONObject;
begin
  ReadTimer.Enabled := False;
  B := Current(Net);
  if (B = nil) or not Looking or Reading or (Page.LastId <= LastRead) then
    Exit;
  LastRead := Page.LastId;
  B.Integers['unread'] := 0;
  B.Integers['mentions'] := 0;
  B.Int64s['read'] := LastRead;
  ApiPostAsync('/api/myirc/read', ['buffer', IntToStr(FWindow), 'line', IntToStr(LastRead)], nil, 0, 'irc-read-' + IntToStr(FWindow));
  Changed;
end;

procedure TIrcFrame.LinesScroll(Sender: TObject);
begin
  if Drawing or (FWindow = 0) or Reading then
    Exit;
  Pinned := Lines.ScrollY >= Lines.ContentHeight - Lines.ClientHeight - 4;
  if Pinned then
    Below := 0;
  DrawDown;
  if not Pinned and (Lines.ScrollY < 300) then
    LoadOlder;
end;

procedure TIrcFrame.LinesResize(Sender: TObject);
begin
  if (FWindow = 0) or Drawing then
    Exit;
  if Pinned then
    Lines.ScrollTo(MaxInt);
  DrawDown;
  Fill;
end;

procedure TIrcFrame.LinesKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
begin
  // End goes to the newest, like the button
  if (Key = VK_END) and (Shift = []) then
  begin
    Key := 0;
    DownButtonClick(nil);
  end;
end;

procedure TIrcFrame.DownButtonClick(Sender: TObject);
begin
  Pinned := True;
  Below := 0;
  Lines.ScrollTo(MaxInt);
  DrawDown;
  FocusComposer;
end;

{ --------------------------------------------------- over the lines }

procedure TIrcFrame.DrawHeader;
var
  Net, B: TJSONObject;
  Note, Quiet, Kind: string;
begin
  Quiet := '<font color="' + Hex(Muted(Color, InkOf(Header.Font.Color))) + '">';
  Header.Caption := '';
  Note := '';
  if FNarrow then
    Note := '<a href="rooms:">Channels</a> ' + Quiet + '&rsaquo;</font> ';
  B := Current(Net);
  if B = nil then
  begin
    Header.Caption := Note + '<font size="-15"><b>My IRC</b></font>';
    Exit;
  end;
  Kind := B.Get('kind', '');
  Note := Note + '<font size="-15"><b>' + Escape(Title) + '</b></font>';
  if Kind <> 'server' then
    Note := Note + ' &nbsp;' + Quiet + Escape(IrcPlain(Net.Get('name', ''))) + '</font>';
  if B.Get('muted', False) then
    Note := Note + ' &nbsp;' + Quiet + '<small>muted</small></font>';
  Note := Note + ' &nbsp;<a href="menu:">&#9662;</a><br>' + Quiet + '<small>';
  if Kind = 'server' then
    Note := Note + IrcHtml(IrcServerNote(Net))
  else if B.Get('topic', '') <> '' then
    Note := Note + IrcHtml(UTF8Copy(B.Get('topic', ''), 1, 400))
  else if Kind = 'query' then
    Note := Note + 'A private conversation. IRC does not encrypt it from end to end.'
  else
    Note := Note + 'No topic is set.';
  Header.Caption := Note + '</small></font>';
end;

procedure TIrcFrame.HeaderLinkClick(Sender: TObject; const LinkName: string);
var
  P: TPoint;
begin
  if (LinkName = 'rooms:') and Assigned(FOnShowList) then
    FOnShowList(Self)
  else if LinkName = 'menu:' then
  begin
    P := Mouse.CursorPos;
    PopWindowMenu(FWindow, P.X, P.Y);
  end
  else if WebAddress(LinkName) then
    OpenURL(LinkName);
end;

procedure TIrcFrame.DrawHint;
var
  Net, B: TJSONObject;
  Words, State, Account, Called: string;
begin
  Hint_ := hkNone;
  Words := '';
  B := Current(Net);
  if FTrouble <> '' then
    Words := FTrouble
  else if B <> nil then
  begin
    State := Net.Get('state', '');
    Account := Net.Get('account', '');
    Called := IrcPlain(Net.Get('name', ''));
    if State = 'off' then
    begin
      Words := 'You are not connected to ' + Called + '.';
      Hint_ := hkConnect;
      HintButton.Caption := 'Connect';
    end
    else if State <> 'on' then
      Words := IrcState(Net)
    else if (B.Get('kind', '') = 'channel') and not B.Get('joined', True) then
    begin
      Words := IrcPlain(B.Get('problem', ''));
      if Words = '' then
        Words := 'You are not in this channel.';
      Hint_ := hkJoin;
      HintButton.Caption := 'Join';
    end
    else if (Account <> '') and not Net.Get('certificate', False) then
    begin
      Words := 'Your ' + Called + ' login ends when the connection drops.';
      Hint_ := hkKeep;
      HintButton.Caption := 'Stay logged in';
    end
    else if (Account = '') and not Net.Get('certificate', False) and (B.Get('kind', '') = 'server') then
    begin
      Words := 'You are not logged in to an account on ' + Called + '.';
      Hint_ := hkHow;
      HintButton.Caption := 'How to log in';
    end;
    if (Hint_ in [hkKeep, hkHow]) and (FNotes <> nil) and (FNotes.Values['later-' + IntToStr(Net.Get('id', 0)) + '-' + IntToStr(Ord(Hint_))] = '1') then
      Words := '';
  end;
  HintLabel.Caption := Words;
  HintButton.Visible := Hint_ <> hkNone;
  LaterButton.Visible := Hint_ in [hkKeep, hkHow];
  HintPanel.Visible := Words <> '';
  if Words <> '' then
    HintPanel.Top := ComposerPanel.Top - 1;
end;

procedure TIrcFrame.HintButtonClick(Sender: TObject);
var
  Net, B: TJSONObject;
begin
  B := Current(Net);
  if B = nil then
    Exit;
  MenuWindow := FWindow;
  case Hint_ of
    hkConnect: Post('network/active', ['id', IntToStr(Net.Get('id', 0)), 'on', '1']);
    hkJoin: SayTo(FWindow, '/join ' + B.Get('name', ''));
    hkKeep:
    begin
      WindowMenu.Items.Clear;
      Put(WindowMenu.Items, '', @WindowClick, Ord(wdKeep));
      WindowClick(WindowMenu.Items[0]);
    end;
    hkHow: MessageDlg('Your account on ' + Net.Get('name', ''),
        'Many channels let you in without an account. To use one, type these in the message box, with your own account, password and address filled in.' +
        LineEnding + LineEnding + 'Log in (your password is not stored here):' + LineEnding + '/msg NickServ IDENTIFY account password' +
        LineEnding + LineEnding + 'Register the nick you use now:' + LineEnding + '/msg NickServ REGISTER password email' + LineEnding +
        LineEnding + 'Password lost (/msg NickServ HELP lists what your network has):' + LineEnding + '/msg NickServ SENDPASS account', mtInformation, [mbOK], 0);
  end;
end;

procedure TIrcFrame.LaterButtonClick(Sender: TObject);
var
  Net: TJSONObject;
begin
  if (Current(Net) <> nil) and (FNotes <> nil) then
    FNotes.Values['later-' + IntToStr(Net.Get('id', 0)) + '-' + IntToStr(Ord(Hint_))] := '1';
  DrawHint;
end;

{ ---------------------------------------------------------- people }

procedure TIrcFrame.SetPeopleOn(Value: boolean);
begin
  FPeopleOn := Value;
  Arrange;
  AskPeople;
end;

procedure TIrcFrame.SetTrouble(const Value: string);
begin
  if FTrouble = Value then
    Exit;
  FTrouble := Value;
  DrawHint;
end;

procedure TIrcFrame.SetNarrow(Value: boolean);
begin
  if FNarrow = Value then
    Exit;
  FNarrow := Value;
  Arrange;
  DrawHeader;
end;

{ What stands beside the lines: what was found, else the people. }
procedure TIrcFrame.Arrange;
var
  Net, B: TJSONObject;
  Beside: boolean;
begin
  B := Current(Net);
  Beside := FPeopleOn and (B <> nil) and (B.Get('kind', '') = 'channel') and B.Get('joined', True) and not FindPane.Visible and not FNarrow;
  People.Visible := Beside;
  PeopleSplitter.Visible := Beside;
  if Beside then
    PeopleSplitter.Left := 0;
  ComposerPanel.Visible := B <> nil;
  ShowSearch(Header, SearchEdit, (B <> nil) and (B.Get('kind', '') <> 'server') and (not FNarrow or FindPane.Visible or SearchEdit.Focused));
end;

procedure TIrcFrame.FrameResize(Sender: TObject);
begin
  DrawDown;
end;

{ Plain: the theme's dotted grip is noise between the panes. }
procedure TIrcFrame.SplitterPaint(Sender: TObject);
begin
end;

procedure TIrcFrame.PeopleSoon;
begin
  PeopleTimer.Enabled := True;
end;

procedure TIrcFrame.PeopleTimerTimer(Sender: TObject);
begin
  // a busy channel changes all the time: not asked for while nobody looks
  if not Looking then
    Exit;
  PeopleTimer.Enabled := False;
  AskPeople;
end;

procedure TIrcFrame.AskPeople;
var
  Net, B: TJSONObject;
begin
  B := Current(Net);
  if (B <> nil) and (B.Get('kind', '') = 'channel') then
    ApiGetAsync('/api/myirc/people?' + Query(['buffer', IntToStr(FWindow)]), @PeopleDone, Generation, 'irc-people');
end;

procedure TIrcFrame.PeopleDone(Job: TApiJob);
var
  Answer, Net, B: TJSONObject;
begin
  if (Job.Tag <> Generation) or (Job.Error <> '') then
    Exit;
  Answer := Job.ObjectJSON;
  try
    PeopleList.Free;
    PeopleList := IrcList(Answer, 'people').Clone as TJSONArray;
  finally
    Answer.Free;
  end;
  B := Current(Net);
  // nothing known is not the same as nobody there
  if (B <> nil) and not B.Get('joined', True) then
    PeopleList.Clear;
  if PeopleList.Count > 0 then
    Page.SetPeople(PeopleList)
  else
    Page.SetPeople(nil);
  DrawPeople;
  if not Reading then
    Draw;
end;

procedure TIrcFrame.DrawPeople;
var
  First: integer;
  Chosen: string;
begin
  First := People.TopIndex;
  Chosen := People.NameAt(People.ItemIndex);
  People.Html.Clear;
  PeopleNames.Clear;
  PutRanks(People, PeopleNames, PeopleList, True);
  People.HtmlChanged;
  People.SelectName(Chosen);
  if (First >= 0) and (First < People.Items.Count) then
    People.TopIndex := First;
end;

function TIrcFrame.RankOf(const Nick: string): string;
var
  Item: TJSONEnum;
begin
  Result := '';
  for Item in PeopleList do
    if SameText(TJSONObject(Item.Value).Get('name', ''), Nick) then
      Exit(TJSONObject(Item.Value).Get('rank', ''));
end;

{ A private conversation with somebody in the list; not with oneself. }
procedure TIrcFrame.OpenPerson(const Nick: string);
var
  Net, B: TJSONObject;
  Plain: string;
begin
  B := Current(Net);
  Plain := IrcPlain(Nick);
  // a name goes into a command: it must be one word
  if (B <> nil) and (Plain <> '') and (Plain.IndexOfAny([' ', #9]) < 0) and not SameText(Plain, Net.Get('me', '')) then
  begin
    // the list goes away in a conversation, and must not hold the keyboard then
    FocusComposer;
    SayTo(FWindow, '/query ' + Plain);
  end;
end;

procedure TIrcFrame.PeopleContextPopup(Sender: TObject; MousePos: TPoint; var Handled: boolean);
var
  Nick: string;
begin
  Handled := True;
  Nick := People.NameFor(MousePos);
  if Nick <> '' then
    PopPerson(Nick, False);
end;

procedure TIrcFrame.Put(Menu: TMenuItem; const Words: string; Work: TNotifyEvent; Tag_: integer);
var
  Item: TMenuItem;
begin
  Item := TMenuItem.Create(Menu);
  Item.Caption := Words;
  Item.Tag := Tag_;
  Item.OnClick := Work;
  Menu.Add(Item);
end;

procedure TIrcFrame.PopPerson(const Nick: string; Own: boolean);
var
  P: TPoint;
begin
  PersonMenu.Items.Clear;
  FillPerson(PersonMenu.Items, Nick, Own);
  P := Mouse.CursorPos;
  PersonMenu.PopUp(P.X, P.Y);
end;

procedure TIrcFrame.FillPerson(Menu: TMenuItem; const Nick: string; Own: boolean);
var
  Net, B: TJSONObject;
  Mine, Theirs: string;
  Channel: boolean;

  procedure Add(const Words: string; What: TPersonDo);
  begin
    Put(Menu, Words, @PersonClick, Ord(What));
  end;

begin
  PersonNick := IrcPlain(Nick);
  B := Current(Net);
  // a name goes into commands: it must be one word
  if (B = nil) or (PersonNick = '') or (PersonNick.IndexOfAny([' ', #9]) >= 0) then
    Exit;
  Channel := (B.Get('kind', '') = 'channel') and B.Get('joined', True);
  Mine := RankOf(Net.Get('me', ''));
  Theirs := RankOf(PersonNick);
  if Own or SameText(PersonNick, Net.Get('me', '')) then
  begin
    PersonNick := Net.Get('me', '');
    if Channel then
    begin
      if Mine = '' then
        Add('Give me voice', pdMyVoice);
      if Mine <> 'operator' then
        Add('Make me an operator', pdMyOp)
      else
        Add('Stop being an operator', pdMyDeop);
    end;
    Add('Who the network says you are', pdWhois);
    Exit;
  end;
  if Channel then
    Add('Write their name', pdWrite);
  if (B.Get('kind', '') <> 'query') or not SameText(B.Get('name', ''), PersonNick) then
    Add('Message ' + PersonNick, pdMessage);
  Add('Who is this', pdWhois);
  if Channel and (Mine = 'operator') then
  begin
    if Theirs = 'operator' then
      Add('Take operator away', pdDeop)
    else
      Add('Make operator', pdOp);
    if Theirs = 'voice' then
      Add('Take voice away', pdDevoice)
    else if Theirs = '' then
      Add('Give voice', pdVoice);
    Add('Remove from the channel...', pdKick);
    Add('Remove and ban...', pdBan);
  end;
  Add('Ignore...', pdIgnore);
end;

procedure TIrcFrame.PersonClick(Sender: TObject);
var
  Net, B: TJSONObject;
  Nick, Called, Words: string;
  Gen: integer;
begin
  B := Current(Net);
  if B = nil then
    Exit;
  Nick := PersonNick;
  Called := B.Get('name', '');
  Words := '';
  Gen := Generation;
  case TPersonDo(TMenuItem(Sender).Tag) of
    pdWrite:
    begin
      Words := Nick + ' ';
      if Composer.Text = '' then
        Words := Nick + ': ';
      Composer.SelText := Words;
      FocusComposer;
    end;
    pdMessage: SayTo(FWindow, '/query ' + Nick);
    pdWhois: SayTo(FWindow, '/whois ' + Nick);
    pdOp: SayTo(FWindow, '/op ' + Nick);
    pdDeop, pdMyDeop: SayTo(FWindow, '/deop ' + Nick);
    pdVoice: SayTo(FWindow, '/voice ' + Nick);
    pdDevoice: SayTo(FWindow, '/devoice ' + Nick);
    pdMyVoice: SayTo(FWindow, '/cs VOICE ' + Called, False, True);
    pdMyOp: SayTo(FWindow, '/cs OP ' + Called, False, True);
    pdKick:
      if InputQuery('Remove from the channel', 'Remove ' + Nick + ' from ' + Called + '.' + LineEnding + 'Reason (optional, everyone in the channel sees it):', Words) and (Gen = Generation) then
        SayTo(FWindow, Trim('/kick ' + Nick + ' ' + Words));
    pdBan:
      if InputQuery('Remove and ban', 'Remove ' + Nick + ' from ' + Called + ' and ban their address.' + LineEnding + 'Reason (optional, everyone in the channel sees it):', Words) and
        (Gen = Generation) then
        SayTo(FWindow, Trim('/kickban ' + Nick + ' ' + Words));
    pdIgnore:
      if (MessageDlg('Ignore ' + Nick + '? You will not see what they say. /unignore ' + Nick + ' undoes it.', mtConfirmation, [mbYes, mbNo], 0, mbNo) = mrYes) and
        (Gen = Generation) then
        SayTo(FWindow, '/ignore ' + Nick);
  end;
end;

{ --------------------------------------------- what a window can do }

procedure TIrcFrame.PopWindowMenu(Id: int64; X, Y: integer);
var
  Net, B: TJSONObject;
  Kind: string;

  procedure Add(const Words: string; What: TWindowDo);
  begin
    Put(WindowMenu.Items, Words, @WindowClick, Ord(What));
  end;

begin
  B := FindBuffer(FData, Id, Net);
  if B = nil then
    Exit;
  MenuWindow := Id;
  Kind := B.Get('kind', '');
  WindowMenu.Items.Clear;
  if Kind = 'server' then
  begin
    if Net.Get('active', False) then
      Add('Disconnect', wdDisconnect)
    else
      Add('Connect', wdConnect);
    Add('Join a channel...', wdJoin);
    Add('Change this network...', wdChange);
    if Net.Get('certificate', False) then
      Add('Stop logging in automatically...', wdForget)
    else if (Net.Get('state', '') = 'on') and (Net.Get('account', '') <> '') then
      Add('Stay logged in without a password...', wdKeep);
  end;
  if (Kind = 'channel') and B.Get('joined', True) then
  begin
    Add('Topic...', wdTopic);
    Add('Banned people...', wdBans);
  end;
  if B.Get('muted', False) then
    Add('Stop muting', wdUnmute)
  else
    Add('Mute', wdMute);
  if Kind <> 'server' then
    if B.Get('reactions', True) then
      Add('Turn reactions off here', wdReactOff)
    else
      Add('Turn reactions on here', wdReactOn);
  Add('Clear history...', wdClear);
  if Kind = 'channel' then
    Add('Leave channel...', wdLeave)
  else if Kind = 'query' then
    Add('Close conversation', wdLeave)
  else
    Add('Delete this network...', wdDelete);
  WindowMenu.PopUp(X, Y);
end;

procedure TIrcFrame.WindowClick(Sender: TObject);
var
  Net, B: TJSONObject;
  What: TWindowDo;
  Window_, NetId, Called, NetName, Ask: string;
  Epoch: integer;
  Topic, Was: string;
  Id: int64;
begin
  B := FindBuffer(FData, MenuWindow, Net);
  if B = nil then
    Exit;
  What := TWindowDo(TMenuItem(Sender).Tag);
  Window_ := IntToStr(MenuWindow);
  NetId := IntToStr(Net.Get('id', 0));
  NetName := IrcPlain(Net.Get('name', ''));
  Called := IrcPlain(B.Get('name', ''));
  if B.Get('kind', '') = 'server' then
    Called := NetName;
  Id := MenuWindow;
  Was := IrcPlain(B.Get('topic', ''));
  Topic := Was;
  Ask := '';
  case What of
    wdKeep: Ask := 'Stay logged in to ' + NetName + ' as ' + IrcPlain(Net.Get('account', '')) + '?' + LineEnding + LineEnding +
        'The site makes a certificate for you and adds it to your account there through NickServ. From the next connection on it logs you in, and your password is still not stored. '
        + 'Whoever runs the site could use the certificate too; you can take it back in this menu, or with NickServ''s CERT DEL from any IRC client.';
    wdForget: Ask := 'Stop logging in to ' + NetName + ' automatically? You will then log in with your password each time you connect.';
    wdClear: Ask := 'Delete the history of ' + Called + ' kept on the site? This cannot be undone.';
    wdLeave:
      if B.Get('kind', '') = 'channel' then
        Ask := 'Leave ' + Called + '? Its history kept on the site is deleted.';
    wdDelete: Ask := 'Delete ' + NetName + '? You are disconnected from it, and its channels, messages and history kept on the site are gone for good.';
  end;
  Epoch := ApiEpoch;
  if (Ask <> '') and (MessageDlg(Ask, mtConfirmation, [mbYes, mbNo], 0, mbNo) <> mrYes) then
    Exit;
  if Epoch <> ApiEpoch then
    Exit;
  case What of
    wdConnect: Post('network/active', ['id', NetId, 'on', '1']);
    wdDisconnect: Post('network/active', ['id', NetId, 'on', '0']);
    wdKeep: Post('login/keep', ['id', NetId]);
    wdForget: Post('login/forget', ['id', NetId]);
    wdJoin: JoinOn(MenuWindow);
    wdChange:
      if EditNetwork(FData, Net, '') <> 0 then
        LoadList;
    wdTopic:
      // the list may be read again while the question is open: B is not used after it
      if InputQuery('Topic of ' + Called, 'Many channels let only operators change it.', Topic) and (Epoch = ApiEpoch) and (Topic <> Was) then
        if Trim(Topic) = '' then
          SayTo(Id, '/quote TOPIC ' + Called + ' :')
        else
          SayTo(Id, '/topic ' + Trim(Topic));
    wdBans: ShowBans(Id, Called);
    wdMute: Post('mute', ['buffer', Window_, 'on', '1']);
    wdUnmute: Post('mute', ['buffer', Window_, 'on', '0']);
    wdReactOn: Post('reactions', ['buffer', Window_, 'on', '1']);
    wdReactOff: Post('reactions', ['buffer', Window_, 'on', '0']);
    wdClear: Post('clear', ['buffer', Window_]);
    wdLeave: Post('close', ['buffer', Window_]);
    wdDelete: Post('network/delete', ['id', NetId]);
  end;
end;

procedure TIrcFrame.AddNetwork;
var
  Id: int64;
  Net: TJSONObject;
  Item: TJSONEnum;
begin
  if FData = nil then
    Exit;
  Id := EditNetwork(FData, nil, IrcNickFrom(FMemberName));
  if Id = 0 then
    Exit;
  LoadList;
  for Item in IrcList(FData, 'networks') do
  begin
    Net := TJSONObject(Item.Value);
    if (Net.Get('id', int64(0)) = Id) and (ServerBuffer(Net) <> nil) then
      Open(ServerBuffer(Net).Get('id', int64(0)));
  end;
end;

procedure TIrcFrame.JoinOn(Id: int64);
var
  Net: TJSONObject;
  Opened: int64;
begin
  if (FindBuffer(FData, Id, Net) = nil) or (ServerBuffer(Net) = nil) then
    Exit;
  Opened := JoinChannel(ServerBuffer(Net).Get('id', int64(0)), IrcPlain(Net.Get('name', '')));
  if Opened <> 0 then
    WantOpen := Opened;
  LoadList;
end;

{ --------------------------------------------------------- writing }

procedure TIrcFrame.FocusComposer;
begin
  if Composer.CanFocus then
    Composer.SetFocus;
end;

procedure TIrcFrame.PutWords(const Words: string);
begin
  Composer.Text := Words;
  Composer.SelStart := UTF8Length(Words);
end;

procedure TIrcFrame.KeepDraft;
var
  Net, B: TJSONObject;
  Words: string;
begin
  B := Current(Net);
  if B = nil then
    Exit;
  Words := Composer.Text;
  // while older lines are shown, the member's own text is the draft
  if SentAt >= 0 then
    Words := Typed;
  if IrcSecret(Words, B.Get('kind', ''), B.Get('name', '')) then
    Words := '';
  Drafts.Values[IntToStr(FWindow)] := StringReplace(Words, LineEnding, #1, [rfReplaceAll]);
end;

procedure TIrcFrame.ComposerChange(Sender: TObject);
var
  Words: string;
  At: integer;
begin
  // the Enter that sent, taken out again while the send is on its way
  if Sending and EnterSlippedIn(Composer.Text, BoxText, At) then
  begin
    Composer.Text := BoxText;
    Composer.SelStart := At;
    Exit;
  end;
  // GTK 3 writes the Tab that completes a name into the box as well
  Words := Composer.Text;
  if not Completing and (Pos(#9, Words) > 0) then
  begin
    Completing := True;
    try
      At := Composer.SelStart;
      Composer.Text := StringReplace(Words, #9, '', [rfReplaceAll]);
      Composer.SelStart := Max(0, At - Length(Words) + Length(Composer.Text));
    finally
      Completing := False;
    end;
  end;
  // while Tab puts a name in, the box is empty for a moment
  if not Completing and (Composer.Text <> FitText) then
    Fits.Clear;
end;

function TIrcFrame.Recall(Step: integer): boolean;
var
  Own: TStringList;
  I, Next: integer;
  Front: string;
begin
  Result := False;
  Front := IntToStr(FWindow) + '=';
  Own := TStringList.Create;
  try
    for I := 0 to Sent.Count - 1 do
      if Sent[I].StartsWith(Front) then
        Own.Add(Copy(Sent[I], Length(Front) + 1, MaxInt));
    if (Own.Count = 0) or ((SentAt < 0) and (Step > 0)) then
      Exit;
    Result := True;
    Next := SentAt + Step;
    if SentAt < 0 then
    begin
      Next := Own.Count - 1;
      Typed := Composer.Text;
    end;
    if Next < 0 then
      Exit;
    if Next >= Own.Count then
    begin
      SentAt := -1;
      PutWords(Typed);
      Exit;
    end;
    SentAt := Next;
    PutWords(StringReplace(Own[Next], #1, LineEnding, [rfReplaceAll]));
  finally
    Own.Free;
  end;
end;

function TIrcFrame.Complete(Step: integer): boolean;
var
  Before, Word_, Whole: string;
  Speakers, Channels, Names: TStringList;
  Net, B: TJSONObject;
  Item: TJSONEnum;
  At: integer;
begin
  Result := False;
  B := Current(Net);
  if B = nil then
    Exit;
  Whole := Composer.Text;
  At := Composer.SelStart;
  if (Fits.Count > 0) and (Whole = FitText) then
  begin
    // the same Tab again: the next that fits
    Word_ := Fits[FitAt];
    FitAt := (FitAt + Step + Fits.Count) mod Fits.Count;
  end
  else
  begin
    Fits.Clear;
    Before := UTF8Copy(Whole, 1, At);
    Word_ := Copy(Before, LastDelimiter(' ' + #9 + #10 + #13, Before) + 1, MaxInt);
    if Word_ = '' then
      Exit;
    Speakers := TStringList.Create;
    Channels := TStringList.Create;
    Names := TStringList.Create;
    try
      Page.Speakers(Speakers);
      Names.Assign(PeopleNames);
      if B.Get('kind', '') = 'query' then
        Names.Add(B.Get('name', ''));
      for Item in IrcList(Net, 'buffers') do
        if TJSONObject(Item.Value).Get('kind', '') = 'channel' then
          Channels.Add(TJSONObject(Item.Value).Get('name', ''));
      IrcComplete(Word_, Word_ = Before, Speakers, Names, Channels, Net.Get('me', ''), Fits);
    finally
      Names.Free;
      Channels.Free;
      Speakers.Free;
    end;
    Result := True;
    if Fits.Count = 0 then
      Exit;
    FitAt := 0;
    if Step < 0 then
      FitAt := Fits.Count - 1;
    FitStart := At - UTF8Length(Word_);
  end;
  Result := True;
  Whole := UTF8Copy(Whole, 1, FitStart) + Fits[FitAt] + UTF8Copy(Whole, FitStart + UTF8Length(Word_) + 1, MaxInt);
  Completing := True;
  try
    Composer.Text := Whole;
  finally
    Completing := False;
  end;
  FitText := Composer.Text;
  Composer.SelStart := FitStart + UTF8Length(Fits[FitAt]);
end;

procedure TIrcFrame.ComposerKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
begin
  if (Key = VK_RETURN) and (Shift = []) then
  begin
    Key := 0;
    SendButtonClick(nil);
  end
  else if (Key = VK_RETURN) and (Shift = [ssShift]) then
  begin
    Key := 0;
    Composer.SelText := LineEnding;
  end
  else if (Key = VK_TAB) and ((Shift = []) or (Shift = [ssShift])) then
  begin
    // with nothing to complete, Tab goes on to the next control
    Key := 0;
    if Shift = [ssShift] then
    begin
      if (Fits.Count = 0) or not Complete(-1) then
        SelectNext(Composer, False, True);
    end
    else if not Complete(1) then
      SelectNext(Composer, True, True);
  end
  else if (Key = VK_UP) and (Shift = []) and (Pos(#10, UTF8Copy(Composer.Text, 1, Composer.SelStart)) = 0) then
  begin
    if Recall(-1) then
      Key := 0;
  end
  else if (Key = VK_DOWN) and (Shift = []) and (SentAt >= 0) and (Pos(#10, UTF8Copy(Composer.Text, Composer.SelStart + 1, MaxInt)) = 0) then
  begin
    if Recall(1) then
      Key := 0;
  end;
end;

procedure TIrcFrame.SendButtonClick(Sender: TObject);
var
  Words: string;
  Count: integer;
  Parts: TStringArray;
begin
  Words := TrimRight(Composer.Text);
  if Sending or (Words = '') or (FWindow = 0) then
    Exit;
  if SameText(Trim(Words), '/help') then
  begin
    PutWords('');
    ShowCommands;
    Exit;
  end;
  Parts := Words.Split([#10]);
  Count := Length(Parts);
  if (Count > 3) and (MessageDlg('Send ' + IntToStr(Count) + ' lines? Each goes out as a message of its own, 10 at most at a time.',
    mtConfirmation, [mbYes, mbNo], 0, mbNo) <> mrYes) then
    Exit;
  SayTo(FWindow, Words, True);
end;

{ Typed_ says the words are the ones in the box: they are taken out of it
  once the server has them.  Stay keeps this window open whatever comes. }
procedure TIrcFrame.SayTo(Id: int64; const Words: string; Typed_: boolean; Stay: boolean);
var
  Context: string;
begin
  Context := '';
  if Stay then
    Context := 'stay';
  if Typed_ then
  begin
    Context := 'typed';
    Sending := True;
    SendButton.Enabled := False;
    LineText := Words;
    BoxText := Composer.Text;
  end;
  ApiPostAsync('/api/myirc/say', ['buffer', IntToStr(Id), 'text', StringReplace(Words, LineEnding, #10, [rfReplaceAll])], @SayDone, integer(Id), '', Context);
end;

procedure TIrcFrame.SayDone(Job: TApiJob);
var
  Net, B, Answer: TJSONObject;
  Words, Raw: string;
  Opened: int64;
  I, Own: integer;
begin
  Words := LineText;
  Raw := Words;
  if Job.Context = 'typed' then
  begin
    Sending := False;
    SendButton.Enabled := True;
    LineText := '';
    BoxText := '';
  end;
  if Job.Error <> '' then
  begin
    if not Job.ErrorHandled then
      NoticeToast.Show(Job.Error);
    Exit;
  end;
  if Job.Context = 'stay' then
    NoticeToast.Show('Asked ChanServ.');
  if Job.Context = 'typed' then
  begin
    B := FindBuffer(FData, Job.Tag, Net);
    if (B <> nil) and not IrcSecret(Words, B.Get('kind', ''), B.Get('name', '')) then
    begin
      Words := IntToStr(Job.Tag) + '=' + StringReplace(Words, LineEnding, #1, [rfReplaceAll]);
      if Sent.IndexOf(Words) >= 0 then
        Sent.Delete(Sent.IndexOf(Words));
      Sent.Add(Words);
      Own := 0;
      for I := Sent.Count - 1 downto 0 do
        if Sent[I].StartsWith(IntToStr(Job.Tag) + '=') then
        begin
          Inc(Own);
          if Own > MostSent then
            Sent.Delete(I);
        end;
    end;
    if Job.Tag = FWindow then
    begin
      // what was typed on meanwhile stays
      SentAt := -1;
      Typed := '';
      if string(Composer.Text).StartsWith(Raw) then
        PutWords(TrimLeft(Copy(Composer.Text, Length(Raw) + 1, MaxInt)));
      DownButtonClick(nil);
    end
    else
      Drafts.Values[IntToStr(Job.Tag)] := '';
  end;
  Answer := Job.ObjectJSON;
  try
    Opened := Answer.Get('open', int64(0));
  finally
    Answer.Free;
  end;
  if (Opened <> 0) and (Job.Context <> 'stay') then
    if FindBuffer(FData, Opened, Net) <> nil then
      Open(Opened)
    else
    begin
      WantOpen := Opened;
      LoadList;
    end;
  // without the live connection nothing else brings the line
  if LiveId = '' then
    CatchUp;
end;

procedure TIrcFrame.ShowCommands;
const
  Words: array[0..20] of string = ('/join #channel [key]: join a channel', '/part [reason]: leave this channel', '/msg nick words: send a private message',
    '/query nick: open a private conversation', '/me words: say what you do', '/notice nick words: send a notice', '/nick name: change your nick',
    '/whois nick: ask who someone is', '/away [words], /back: say that you are away, or back', '/names, /list [pattern]: who is here, or which channels there are',
    '/ignore [nick], /unignore nick: stop seeing what someone says, or see it again', '/topic words: change the topic',
    '/op, /deop, /voice, /devoice nick: give someone a rank, or take it away', '/kick nick [reason], /kickban nick [reason]: remove someone, or remove and ban them',
    '/ban, /unban nick or mask, /bans: ban someone, lift a ban, or list the bans', '/quiet, /unquiet nick: let someone read but not talk, if the network supports it',
    '/invite nick [#channel], /mode +m: invite someone, or change how the channel works',
    '/ns words, /cs words: write to NickServ or ChanServ', '/quote line: send a raw line to the server',
    '/close: close this window', '//words: say something that starts with a slash');
var
  Line, Whole: string;
begin
  Whole := '';
  for Line in Words do
    Whole := Whole + Line + LineEnding;
  MessageDlg('Commands', Trim(Whole), mtInformation, [mbOK], 0);
end;

{ ------------------------------------------------ menus of a line }

procedure TIrcFrame.LinesLinkClick(Sender: TObject; LineIndex: integer; const LinkName: string);
var
  Id: int64;
  L: TJSONObject;
begin
  Id := StrToInt64Def(Copy(LinkName, Pos(':', LinkName) + 1, MaxInt), 0);
  if LinkName.StartsWith('nick:') then
  begin
    L := Page.Find(Id);
    if L <> nil then
      PopPerson(Page.NowCalled(L), L.Get('self', False));
  end
  else if LinkName.StartsWith('fold:') then
  begin
    Page.ToggleFold(Id);
    Draw;
    Fill;
  end
  else if LinkName = 'net:new' then
    AddNetwork
  else if LinkName = 'again:' then
    Open(FWindow)
  else if WebAddress(LinkName) then
    OpenURL(LinkName);
end;

function FaceOf(const Kind: string): string;
begin
  case Kind of
    'liked': Result := '👍 ';
    'loved': Result := '❤️ ';
    'laughed': Result := '😂 ';
    'cheered': Result := '🎉 ';
    'notamused': Result := '😒 ';
    else
      Result := '';
  end;
end;

procedure TIrcFrame.LineMenuPopup(Sender: TObject);
var
  P: TPoint;
  I: integer;
  L, Net, B: TJSONObject;
  More, Entry: TMenuItem;
  Item: TJSONEnum;
  Kind: string;
begin
  LineMenu.Items.Clear;
  MenuLine := 0;
  P := Lines.ScreenToClient(Mouse.CursorPos);
  I := Lines.EntryAt(P.X, P.Y);
  B := Current(Net);
  if (I < 0) or (I > High(DrawnIds)) or (B = nil) then
    Exit;
  MenuLine := DrawnIds[I];
  L := Page.Find(MenuLine);
  if L = nil then
    Exit;
  if Lines.HasSelection then
    Put(LineMenu.Items, 'Copy the selected text', @CopyClick, 1)
  else
    Put(LineMenu.Items, 'Copy', @CopyClick, 0);
  if WebAddress(Lines.HoverLink) then
  begin
    Put(LineMenu.Items, 'Copy link address', @CopyClick, 2);
    LineMenu.Items[LineMenu.Items.Count - 1].Hint := Lines.HoverLink;
  end;
  Kind := L.Get('kind', '');
  if not IrcTalk(L) then
  begin
    // the head of an open fold has the same line as the one under it
    if Page.ClosedFold(MenuLine) or ((I < High(DrawnIds)) and (DrawnIds[I + 1] = MenuLine)) then
      Exit;
    if (Kind = 'join') or (Kind = 'part') or (Kind = 'quit') or (Kind = 'nick') or (Kind = 'mode') or (Kind = 'kick') then
    begin
      Put(LineMenu.Items, '-', nil, 0);
      if Kind = 'kick' then
        // the one who was removed: nick is who did it
        FillPerson(LineMenu.Items, Copy(L.Get('text', ''), 1, Pos(': ', L.Get('text', '') + ': ') - 1), False)
      else
        FillPerson(LineMenu.Items, Page.NowCalled(L), L.Get('self', False));
    end;
    Exit;
  end;
  if B.Get('reactions', True) and (B.Get('kind', '') <> 'server') and not L.Get('self', False) and (Kind <> 'notice') and (IrcList(FData, 'reactions').Count > 0) then
  begin
    // sent as a line, which everyone in the channel sees
    More := TMenuItem.Create(LineMenu);
    More.Caption := 'React with a line';
    LineMenu.Items.Add(More);
    for Item in IrcList(FData, 'reactions') do
    begin
      Entry := TMenuItem.Create(More);
      Entry.Caption := FaceOf(TJSONObject(Item.Value).Get('id', '')) + TJSONObject(Item.Value).Get('words', '');
      Entry.Hint := TJSONObject(Item.Value).Get('id', '');
      Entry.OnClick := @ReactClick;
      More.Add(Entry);
    end;
  end;
  Put(LineMenu.Items, '-', nil, 0);
  FillPerson(LineMenu.Items, Page.NowCalled(L), L.Get('self', False));
end;

procedure TIrcFrame.ReactClick(Sender: TObject);
begin
  ApiPostAsync('/api/myirc/react', ['line', IntToStr(MenuLine), 'kind', TMenuItem(Sender).Hint], @PostDone);
end;

procedure TIrcFrame.CopyClick(Sender: TObject);
var
  L: TJSONObject;
begin
  L := Page.Find(MenuLine);
  case TMenuItem(Sender).Tag of
    0:
      if L <> nil then
        if IrcTalk(L) then
          Clipboard.AsText := IrcPlain(L.Get('text', ''))
        else
          Clipboard.AsText := IrcPlain(IrcEvent(L));
    1: Lines.CopyToClipboard;
    2: Clipboard.AsText := TMenuItem(Sender).Hint;
  end;
end;

{ ------------------------------------------------------- searching }

procedure TIrcFrame.Search;
var
  Net, B: TJSONObject;
begin
  B := Current(Net);
  if (B = nil) or (B.Get('kind', '') = 'server') then
    Exit;
  ShowSearch(Header, SearchEdit, True);
  if SearchEdit.CanFocus then
    SearchEdit.SetFocus;
end;

procedure TIrcFrame.SearchEditKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    Key := 0;
    SearchEdit.Clear;
    FocusComposer;
    FindClosed(nil);
  end
  else if (Key = VK_RETURN) and (Trim(SearchEdit.Text) <> '') then
  begin
    Key := 0;
    FindPane.Visible := True;
    Arrange;
    FindPane.SearchIrc(FWindow, Title, Trim(SearchEdit.Text));
  end;
end;

procedure TIrcFrame.FindClosed(Sender: TObject);
begin
  FindPane.Clear;
  FindPane.Visible := False;
  Arrange;
end;

procedure TIrcFrame.Found(const Room, Link: string);
begin
  if Link.StartsWith('line:') then
    GoToLine(StrToInt64Def(Copy(Link, 6, MaxInt), 0));
end;

procedure TIrcFrame.GoToLine(Id: int64);
var
  I, B: integer;
begin
  Sought := 0;
  Pinned := False;
  if Page.Find(Id) = nil then
  begin
    if Page.More and (Id < Page.FirstId) and (Page.Count < MostSought) then
    begin
      Sought := Id;
      LoadOlder;
    end
    else
    begin
      Draw;
      NoticeToast.Show('That line is too far back to go to.');
    end;
    Exit;
  end;
  Page.Reveal(Id);
  FlashId := Id;
  Draw;
  for I := 0 to High(DrawnIds) do
    if DrawnIds[I] = Id then
      for B := 0 to Lines.BlockCount - 1 do
        if Lines.Block(B).Entry = I then
        begin
          Lines.ScrollTo(Max(0, Lines.Block(B).Bounds.Top - Lines.ClientHeight div 3));
          Exit;
        end;
end;

{ ---------------------------------------------------------- colors }

procedure TIrcFrame.Retheme;
var
  Dim, Ink: string;
begin
  Page.Dark := IsDark(Lines.Color);
  StripeMemo(Lines);
  // a line of IRC is one row: stripes under them would be restless
  Lines.AlternateColor := clNone;
  Dim := Hex(Muted(Lines.Color, InkOf(Lines.Font.Color)));
  Ink := Hex(InkOf(Lines.Font.Color));
  Lines.StyleSheet.Add('.t, .event .s, .event .w, .event .nick, .notice .s, .notice .w, .fold { color: ' + Dim + ' }');
  Lines.StyleSheet.Add('.empty { color: ' + Ink + ' }');
  HeaderRule.Pen.Color := Mix(Color, InkOf(Header.Font.Color), 0.2);
  HeaderRule.Brush.Color := HeaderRule.Pen.Color;
  FindPane.Retheme;
  DrawHeader;
  DrawPeople;
  Draw;
end;

end.
