unit DeskFind;

{ A list of messages from somewhere else, beside the channel: what a search
  found, in a channel, a conversation or a window of My IRC, or what is
  pinned.  A click on one takes the reader there. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, fpjson, InkMemo, InkPage, DeskContent, DeskNet;

type
  TFindPick = procedure(const Room, Link: string) of object;

  TFindFrame = class(TFrame)
    HeadPanel: TPanel;
    TitleLabel: TLabel;
    CloseButton: TButton;
    Everywhere: TCheckBox;
    HeadRule: TShape;
    Results: TInkMemo;
    procedure CloseButtonClick(Sender: TObject);
    procedure EverywhereClick(Sender: TObject);
    procedure ResultsLinkClick(Sender: TObject; LineIndex: integer; const LinkName: string);
    procedure ResultsKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    procedure ResultsResource(Sender: TObject; const URL: string; Destination: TStream; var Handled: boolean);
  private
    Generation: integer;
    Room, Words: string;  // what was asked
    Irc: int64;           // the window of My IRC that is searched, 0 for the site
    Matches: TJSONArray;
    Previews: TPreviewState;
    HasOlder: boolean;
    FOnPick: TFindPick;
    FOnClose: TNotifyEvent;
    FOnPicture: TInkPageResourceEvent;
    procedure Ask(Before: int64);
    procedure SearchDone(Job: TApiJob);
    procedure PinsDone(Job: TApiJob);
    procedure Say(const Note: string);
    procedure Pick(const ARoom, Link: string);
    function EntryHtml(Msg: TJSONObject): string;
    procedure Render;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { Looks for AWords in the channel or the conversation ('@name') ARoom. }
    procedure Search(const ARoom, AWords: string);
    { The same in a window of My IRC, called Title. }
    procedure SearchIrc(Window: int64; const Title, AWords: string);
    procedure ShowPins(const ARoom: string);
    procedure Clear;
    procedure Retheme;
    procedure PictureArrived(const URL: string);
    { Room is '' for a line of My IRC, whose Link is line:id. }
    property OnPick: TFindPick read FOnPick write FOnPick;
    property OnClose: TNotifyEvent read FOnClose write FOnClose;
    property OnPicture: TInkPageResourceEvent read FOnPicture write FOnPicture;
  end;

implementation

uses
  LCLType, LCLIntf, Graphics, InkMarkdown, DeskView, DeskIrc;

  {$R *.lfm}

constructor TFindFrame.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Matches := TJSONArray.Create;
  Previews := TPreviewState.Create;
end;

destructor TFindFrame.Destroy;
begin
  ApiForgetReceiver(Self);
  Previews.Free;
  Matches.Free;
  inherited Destroy;
end;

procedure TFindFrame.Retheme;
begin
  StripeMemo(Results);
  HeadRule.Pen.Color := Mix(Color, InkOf(TitleLabel.Font.Color), 0.2);
  HeadRule.Brush.Color := HeadRule.Pen.Color;
  Render;
end;

procedure TFindFrame.PictureArrived(const URL: string);
begin
  Results.ResourceChanged(URL);
end;

procedure TFindFrame.Clear;
begin
  Inc(Generation);
  Matches.Clear;
  Previews.Clear;
  Words := '';
  HasOlder := False;
  Results.Clear;
end;

procedure TFindFrame.CloseButtonClick(Sender: TObject);
begin
  Clear;
  if Assigned(FOnClose) then
    FOnClose(Self);
end;

procedure TFindFrame.Search(const ARoom, AWords: string);
begin
  Clear;
  Room := ARoom;
  Words := AWords;
  Irc := 0;
  Everywhere.Visible := not Room.StartsWith('@');
  if Everywhere.Checked and Everywhere.Visible then
    TitleLabel.Caption := 'Found everywhere'
  else if Room.StartsWith('@') then
    TitleLabel.Caption := 'Found with ' + Copy(Room, 2, MaxInt)
  else
    TitleLabel.Caption := 'Found in #' + Room;
  Ask(0);
end;

procedure TFindFrame.SearchIrc(Window: int64; const Title, AWords: string);
begin
  Clear;
  Room := '';
  Words := AWords;
  Irc := Window;
  Everywhere.Visible := False;
  TitleLabel.Caption := 'Found in ' + Title;
  Ask(0);
end;

procedure TFindFrame.ShowPins(const ARoom: string);
begin
  Clear;
  Room := ARoom;
  Irc := 0;
  Everywhere.Visible := False;
  TitleLabel.Caption := 'Pinned in #' + Room;
  ApiGetAsync('/api/pins?' + Query(['room', Room]), @PinsDone, Generation);
end;

procedure TFindFrame.EverywhereClick(Sender: TObject);
begin
  if Words <> '' then
    Search(Room, Words);
end;

procedure TFindFrame.Ask(Before: int64);
var
  Path: string;
begin
  if Irc <> 0 then
    Path := '/api/myirc/search?' + Query(['buffer', IntToStr(Irc), 'q', Words])
  else if Room.StartsWith('@') then
    Path := '/api/dm/search?' + Query(['with', Copy(Room, 2, MaxInt), 'q', Words])
  else if Everywhere.Checked then
    Path := '/api/search?' + Query(['q', Words])
  else
    Path := '/api/search?' + Query(['q', Words, 'room', Room]);
  if Before > 0 then
    Path := Path + '&' + Query(['before', IntToStr(Before)]);
  ApiGetAsync(Path, @SearchDone, Generation);
end;

procedure TFindFrame.Say(const Note: string);
begin
  Results.Clear;
  Results.AppendBlock(EmptyHtml(Escape(Note)), itfHTML);
end;

procedure TFindFrame.SearchDone(Job: TApiJob);
var
  Answer: TJSONData;
  List: TJSONArray;
  I, At: integer;
begin
  if (Job.Tag <> Generation) or Job.ErrorHandled then
    Exit;
  if Job.Error <> '' then
  begin
    Say(Job.Error);
    Exit;
  end;
  Answer := Job.JSON;
  try
    List := nil;
    if Answer is TJSONArray then
      List := TJSONArray(Answer)
    else if Answer is TJSONObject then
      List := ArrayOf(TJSONObject(Answer), 'lines');
    if List = nil then
      Exit;
    HasOlder := List.Count >= 50;
    if Irc <> 0 then
      HasOlder := (Answer is TJSONObject) and TJSONObject(Answer).Get('more', False)
    else if Room.StartsWith('@') then
      HasOlder := List.Count >= 100;
    At := Matches.Count;
    for I := 0 to List.Count - 1 do
      if List[I] is TJSONObject then
        // a conversation comes oldest first: turned round, like the rest
        if (Irc = 0) and Room.StartsWith('@') then
          Matches.Insert(At, DmAsMessage(List.Objects[I]))
        else
          Matches.Add(List.Objects[I].Clone);
    if Matches.Count = 0 then
      Say('Nothing found.')
    else
      Render;
    if At = 0 then
      Results.ScrollTo(0);
  finally
    Answer.Free;
  end;
end;

procedure TFindFrame.PinsDone(Job: TApiJob);
var
  List: TJSONArray;
begin
  if (Job.Tag <> Generation) or Job.ErrorHandled then
    Exit;
  if Job.Error <> '' then
  begin
    Say(Job.Error);
    Exit;
  end;
  List := Job.ArrayJSON;
  Matches.Free;
  Matches := List;
  if Matches.Count = 0 then
    Say('Nothing is pinned here.')
  else
    Render;
end;

function TFindFrame.EntryHtml(Msg: TJSONObject): string;
var
  Id, Where, GoTo_: string;
begin
  Id := IntToStr(Msg.Get('id', int64(0)));
  if Irc <> 0 then
    Exit('<p class="who"><b>' + Escape(IrcPlain(Msg.Get('nick', ''))) + '</b> &nbsp;<a class="at" href="line:' + Id + '">' + Escape(WhenText(Msg)) +
      '</a></p><p>' + IrcHtml(Msg.Get('text', '')) + '</p>');
  Where := Msg.Get('room', Room);
  GoTo_ := '<a href="msg:' + Escape(Where) + ':' + Id + '">go to the message</a>';
  if Msg.Get('parent', 0) > 0 then
    GoTo_ := '<a href="thread:' + Escape(Where) + ':' + IntToStr(Msg.Get('parent', 0)) + '">open the thread</a>';
  Result := MessageHtml(Msg, False, Previews.IsOpen(Msg), Previews.FocusId = Msg.Get('id', 0)) + '<p class="at">';
  // named only where it is not the channel beside this list
  if Where <> Room then
    Result := Result + '<a href="room:' + Escape(Where) + '">#' + Escape(Where) + '</a> &middot; ';
  Result := Result + GoTo_ + '</p>';
end;

procedure TFindFrame.Render;
var
  Item: TJSONEnum;
begin
  Results.BeginUpdate;
  try
    Results.Clear;
    for Item in Matches do
      Results.AppendBlock(EntryHtml(TJSONObject(Item.Value)), itfHTML);
    if HasOlder then
      Results.AppendBlock('<p class="empty"><a href="older:">Show older ones</a></p>', itfHTML);
  finally
    Results.EndUpdate;
  end;
end;

procedure TFindFrame.ResultsResource(Sender: TObject; const URL: string; Destination: TStream; var Handled: boolean);
begin
  Handled := True;
  if Assigned(FOnPicture) then
    FOnPicture(Sender, URL, Destination, Handled);
end;

procedure TFindFrame.Pick(const ARoom, Link: string);
begin
  if Assigned(FOnPick) then
    FOnPick(ARoom, Link);
end;

procedure TFindFrame.ResultsLinkClick(Sender: TObject; LineIndex: integer; const LinkName: string);
var
  Parts: TStringArray;
  I, Id: integer;
begin
  // an address from the server's HTML carries the path the site sits under: handled without it
  if SiteLocal(LinkName) <> LinkName then
  begin
    ResultsLinkClick(Sender, LineIndex, SiteLocal(LinkName));
    Exit;
  end;
  Parts := LinkName.Split([':']);
  if LinkName.StartsWith('preview:') then
  begin
    Id := StrToIntDef(Parts[1], 0);
    for I := 0 to Matches.Count - 1 do
      if Matches.Objects[I].Get('id', 0) = Id then
      begin
        Previews.Toggle(Matches.Objects[I]);
        Results.ReplaceBlock(I, EntryHtml(Matches.Objects[I]), itfHTML);
        Break;
      end;
  end
  else if LinkName = 'older:' then
  begin
    HasOlder := False;
    if Matches.Count > 0 then
      Ask(Matches.Objects[Matches.Count - 1].Get('id', int64(0)));
  end
  else if WebAddress(LinkName) then
    OpenURL(LinkName)
  else if LinkName.StartsWith('/') then
    OpenURL(Server + LinkName)
  else if LinkName.StartsWith('line:') then
    Pick('', LinkName)
  else if LinkName.StartsWith('dmquote:') and Room.StartsWith('@') then
    Pick(Room, 'msg:' + Room + ':' + Parts[1])
  else if LinkName.StartsWith('room:') then
    Pick(Parts[1], '')
  else if (LinkName.StartsWith('msg:') or LinkName.StartsWith('thread:')) and (Length(Parts) = 3) then
    Pick(Parts[1], LinkName);
end;

procedure TFindFrame.ResultsKeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
var
  I, B: integer;
  Preview: TJSONObject;
begin
  if (Shift = [ssAlt]) and ((Key = VK_DOWN) or (Key = VK_UP)) then
  begin
    I := Previews.Step(Matches, Key = VK_UP);
    if I >= 0 then
    begin
      Render;
      for B := 0 to Results.BlockCount - 1 do
        if Results.Block(B).Entry = I then
        begin
          Results.ScrollTo(Results.Block(B).Bounds.Top);
          Break;
        end;
    end;
    Key := 0;
  end
  else if (Shift = []) and ((Key = VK_RETURN) or (Key = VK_SPACE)) and (Previews.FocusId > 0) then
  begin
    ResultsLinkClick(Sender, -1, 'preview:' + IntToStr(Previews.FocusId));
    Key := 0;
  end
  else if (Shift = [ssCtrl]) and (Key = VK_RETURN) then
  begin
    for I := 0 to Matches.Count - 1 do
      if TJSONObject(Matches[I]).Get('id', 0) = Previews.FocusId then
      begin
        Preview := PreviewOf(TJSONObject(Matches[I]));
        if Preview <> nil then
          OpenURL(Preview.Get('url', ''));
        Break;
      end;
    Key := 0;
  end;
end;

end.
