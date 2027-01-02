unit DeskRoomList;

{ The list of people beside a channel, and the left column's list: draws the rows of DeskSide, and tells a click on a
  row from one on its arrow, on a heading or on a network's plus. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, StdCtrls, Graphics, InkListBox, DeskSide;

type
  TRowMenuEvent = procedure(Sender: TObject; Index: integer; const Position: TPoint) of object;
  TRowEvent = procedure(Sender: TObject; Index: integer) of object;
  TNameEvent = procedure(const Name: string) of object;

  { The column's colors, mixed from the system's light or dark ones. }
  TSideColors = record
    Ink, Dim, Strong, Active, Hover, Count, CountInk, Hot, Accent: TColor;
  end;

  { Rows of HTML, one line high each.  They are kept beside Items: GTK gives
    a row the width of its text, and with tags in it every row was too wide. }
  TDeskPeople = class(TInkListBox)
  protected
    procedure DrawItem(Index: integer; ARect: TRect; State: TOwnerDrawState); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
    procedure DblClick; override;
  public
    Html: TStringList;
    { The name behind each row, '' for a heading; the form owns them. }
    Names: TStrings;
    { A double click on a name, or Enter. }
    OnOpenName: TNameEvent;
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { Html was filled anew. }
    procedure HtmlChanged;
    { The name behind a row, '' where there is none. }
    function NameAt(Index: integer): string;
    { The row a menu is asked for: under the mouse, or the chosen one when a
      key asked. }
    function NameFor(const MousePos: TPoint): string;
    { Chooses the row of a name; nothing is chosen when it is gone. }
    procedure SelectName(const Who: string);
  end;

  TDeskRoomList = class(TDeskPeople)
  private
  type
    TPress = (prRow, prMenu, prFold, prAdd);
  private
    FRows: TSideRows;
    FCurrent: string;
    FHover: integer;
    FPress: TPress;
    FOnRowMenu: TRowMenuEvent;
    FOnRowFold, FOnRowAdd: TRowEvent;
    function RowAt(Index: integer): TSideRow;
    function ZoneWidth: integer;
    function MenuRight(Index: integer): integer;
    function PressAt(Index, X: integer): TPress;
    procedure SetHover(Index: integer);
    procedure SetCurrent(const Key: string);
  protected
    procedure DrawItem(Index: integer; ARect: TRect; State: TOwnerDrawState); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: integer); override;
    procedure MouseLeave; override;
    procedure DoContextPopup(MousePos: TPoint; var Handled: boolean); override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
  public
    Colors: TSideColors;
    constructor Create(AOwner: TComponent); override;
    procedure MeasureItem(Index: integer; var TheHeight: integer); override;
    procedure Click; override;
    { The rows behind Items, one for one; the form owns them. }
    property Rows: TSideRows read FRows write FRows;
    { The key of the row that is on show beside the list. }
    property Current: string read FCurrent write SetCurrent;
  published
    property OnRowMenu: TRowMenuEvent read FOnRowMenu write FOnRowMenu;
    property OnRowFold: TRowEvent read FOnRowFold write FOnRowFold;
    property OnRowAdd: TRowEvent read FOnRowAdd write FOnRowAdd;
  end;

{ A number in a pill that ends at Right, centered on Middle; returns where it
  begins.  The tabs over the list use it too. }
function DrawCount(Canvas: TCanvas; const Text: string; Right, Middle, Pad: integer; Paper, Ink: TColor): integer;

implementation

uses
  Math, LCLType, LazUTF8, InkDraw, DeskContent, DeskView;

function DrawCount(Canvas: TCanvas; const Text: string; Right, Middle, Pad: integer; Paper, Ink: TColor): integer;
var
  High, Wide: integer;
begin
  High := Canvas.TextHeight('0') + 2;
  Wide := Max(High, Canvas.TextWidth(Text) + 2 * Pad);
  Result := Right - Wide;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := Paper;
  Canvas.Pen.Color := Paper;
  Canvas.RoundRect(Result, Middle - High div 2, Right, Middle - High div 2 + High, High, High);
  Canvas.Brush.Style := bsClear;
  Canvas.Font.Color := Ink;
  Canvas.TextOut(Result + (Wide - Canvas.TextWidth(Text)) div 2, Middle - High div 2 + 1, Text);
end;

constructor TDeskPeople.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Html := TStringList.Create;
  with TCustomListBox(Self) do
    Options := Options - [lboDrawFocusRect];
end;

destructor TDeskPeople.Destroy;
begin
  FreeAndNil(Html);
  inherited Destroy;
end;

procedure TDeskPeople.HtmlChanged;
begin
  if Items.Count <> Html.Count then
  begin
    Items.BeginUpdate;
    try
      while Items.Count > Html.Count do
        Items.Delete(Items.Count - 1);
      while Items.Count < Html.Count do
        Items.Add('');
    finally
      Items.EndUpdate;
    end;
  end;
  Invalidate;
end;

procedure TDeskPeople.DrawItem(Index: integer; ARect: TRect; State: TOwnerDrawState);
begin
  Canvas.Font := Font;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := Color;
  // the left column's color for the row on show; a heading is never chosen
  if (odSelected in State) and (NameAt(Index) <> '') then
    if IsDark(Color) then
      Canvas.Brush.Color := Mix(Color, $FF8C5B, 0.3)
    else
      Canvas.Brush.Color := Mix(Color, $F06A1E, 0.24);
  Canvas.FillRect(ARect);
  ARect.Right := Min(ARect.Right, ClientWidth);
  if (Index < 0) or (Index >= Html.Count) then
    Exit;
  Inc(ARect.Top, Max(0, (ARect.Height - HTMLTextExtentOpt(Canvas, ARect, State - [odSelected], Html[Index], Options).cy) div 2));
  HTMLDrawOpt(Canvas, ARect, State - [odSelected], Html[Index], Options);
end;

function TDeskPeople.NameAt(Index: integer): string;
begin
  Result := '';
  if (Names <> nil) and (Index >= 0) and (Index < Names.Count) then
    Result := Names[Index];
end;

function TDeskPeople.NameFor(const MousePos: TPoint): string;
begin
  if MousePos.X < 0 then
    Result := NameAt(ItemIndex)
  else
    Result := NameAt(ItemAtPos(MousePos, True));
end;

procedure TDeskPeople.SelectName(const Who: string);
begin
  if (Who = '') or (Names = nil) then
    ItemIndex := -1
  else
    ItemIndex := Names.IndexOf(Who);
end;

procedure TDeskPeople.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  Index: integer;
begin
  Index := ItemAtPos(Point(X, Y), True);
  // the menu is about the name it stands at, so that one is chosen too
  if (Button = mbRight) and (NameAt(Index) <> '') then
    ItemIndex := Index;
  inherited MouseDown(Button, Shift, X, Y);
end;

procedure TDeskPeople.KeyDown(var Key: word; Shift: TShiftState);
begin
  if (Key = VK_RETURN) and (Shift = []) and (NameAt(ItemIndex) <> '') and Assigned(OnOpenName) then
  begin
    Key := 0;
    OnOpenName(NameAt(ItemIndex));
    Exit;
  end;
  inherited KeyDown(Key, Shift);
end;

procedure TDeskPeople.DblClick;
var
  Who: string;
begin
  inherited DblClick;
  Who := NameFor(ScreenToClient(Mouse.CursorPos));
  if (Who <> '') and Assigned(OnOpenName) then
    OnOpenName(Who);
end;

constructor TDeskRoomList.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FHover := -1;
end;

function TDeskRoomList.RowAt(Index: integer): TSideRow;
begin
  Result := nil;
  if (FRows <> nil) and (Index >= 0) and (Index < FRows.Count) then
    Result := FRows[Index];
end;

function TDeskRoomList.ZoneWidth: integer;
begin
  Result := Scale96ToFont(24);
end;

function TDeskRoomList.MenuRight(Index: integer): integer;
begin
  Result := Min(ClientWidth, ItemRect(Index).Right) - Scale96ToFont(4);
end;

function TDeskRoomList.PressAt(Index, X: integer): TPress;
var
  Row: TSideRow;
begin
  Result := prRow;
  Row := RowAt(Index);
  if Row = nil then
    Exit;
  if Row.HasMenu and (X >= MenuRight(Index) - ZoneWidth) then
    Result := prMenu
  else if (Row.Kind = skNet) and (X >= MenuRight(Index) - 2 * ZoneWidth) then
    Result := prAdd
  else if (Row.Fold <> '') and ((Row.Key = '') or (X < ZoneWidth)) then
    Result := prFold;
end;

procedure TDeskRoomList.MeasureItem(Index: integer; var TheHeight: integer);
var
  Row: TSideRow;
begin
  TheHeight := Scale96ToFont(28);
  Row := RowAt(Index);
  if Row = nil then
    Exit;
  // the room over a heading keeps the groups apart
  case Row.Kind of
    skGroup: TheHeight := Scale96ToFont(34);
    skNet: TheHeight := Scale96ToFont(38);
    skSub: TheHeight := Scale96ToFont(28);
    skAction: TheHeight := Scale96ToFont(36);
  end;
  if (Index = 0) and (Row.Kind in [skGroup, skNet]) then
    TheHeight := Scale96ToFont(28);
end;

procedure TDeskRoomList.DrawItem(Index: integer; ARect: TRect; State: TOwnerDrawState);
var
  Row: TSideRow;
  Middle, Front, Back, Size, Half: integer;
  Ink, Paper: TColor;
  Here, Pointed: boolean;

  procedure Chevron(X: integer; Down: boolean; Color: TColor);
  begin
    Canvas.Pen.Color := Color;
    if Down then
      Canvas.Polyline([Point(X - 2 * Half, Middle - Half), Point(X, Middle + Half), Point(X + 2 * Half, Middle - Half)])
    else
      Canvas.Polyline([Point(X - Half, Middle - 2 * Half), Point(X + Half, Middle), Point(X - Half, Middle + 2 * Half)]);
  end;

  { Only for those who are invited. }
  procedure Lock(X: integer; Color: TColor);
  var
    W: integer;
  begin
    W := Scale96ToFont(5);
    Canvas.Pen.Color := Color;
    Canvas.Brush.Style := bsClear;
    Canvas.Arc(X - W + 2, Middle - W - 2, X + W - 1, Middle + W - 2, X + W, Middle - 1, X - W, Middle - 1);
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := Color;
    Canvas.FillRect(X - W, Middle - 1, X + W + 1, Middle + W);
    Canvas.Brush.Style := bsClear;
  end;

  procedure Dot(X: integer; Status: TMemberStatus);
  const
    Tints: array[msOffline..msAway] of TColor = ($A0988C, $66A82F, $1A9AE0);
  begin
    if Status = msUnknown then
      Exit;
    Size := Scale96ToFont(4);
    Canvas.Pen.Color := Tints[Status];
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := Tints[Status];
    if Status = msOffline then
      Canvas.Brush.Style := bsClear;
    Canvas.Ellipse(X, Middle - Size, X + 2 * Size, Middle + Size);
    Canvas.Brush.Style := bsClear;
  end;

var
  Words: string;
begin
  if FRows = nil then
  begin
    inherited DrawItem(Index, ARect, State);
    Exit;
  end;
  Row := RowAt(Index);
  ARect.Right := Min(ARect.Right, ClientWidth);
  Canvas.Font := Font;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := Color;
  Canvas.FillRect(ARect);
  if Row = nil then
    Exit;
  Here := (Row.Key <> '') and (Row.Key = FCurrent);
  Pointed := (Index = FHover) or ((Index = ItemIndex) and Focused);
  Half := Max(1, Scale96ToFont(2));
  // a heading's words sit at the foot of its room
  Middle := (ARect.Top + ARect.Bottom) div 2;
  if Row.Kind in [skGroup, skNet] then
    Middle := ARect.Bottom - Scale96ToFont(15);
  if (Row.Kind = skGroup) and (Index = 0) then
    Middle := (ARect.Top + ARect.Bottom) div 2;
  Paper := Color;
  if Here or Pointed then
  begin
    Paper := Colors.Hover;
    if Here then
      Paper := Colors.Active;
    Canvas.Brush.Color := Paper;
    Canvas.Pen.Color := Paper;
    Canvas.RoundRect(ARect.Left + Scale96ToFont(4), Middle - Scale96ToFont(13), ARect.Right - Scale96ToFont(4), Middle + Scale96ToFont(14), Scale96ToFont(8), Scale96ToFont(8));
  end;
  Canvas.Brush.Style := bsClear;
  Canvas.Pen.Width := 1;
  Back := ARect.Right - Scale96ToFont(4);
  Ink := Colors.Ink;
  if Row.Dim then
    Ink := Colors.Dim;
  if Row.Kind in [skGroup, skSub, skAction] then
    Ink := Colors.Dim
  else if (Row.Kind = skNet) or Here or Row.Strong then
    Ink := Colors.Strong;

  // the right end: the menu's arrow, a network's plus, then the number
  if Row.HasMenu then
  begin
    if Pointed or Here then
      Chevron(Back - ZoneWidth div 2, True, Colors.Dim);
  end;
  Dec(Back, ZoneWidth);
  if Row.Kind = skNet then
  begin
    Front := Back - ZoneWidth div 2;
    Canvas.Pen.Color := Colors.Dim;
    Canvas.Line(Front - 2 * Half, Middle, Front + 2 * Half + 1, Middle);
    Canvas.Line(Front, Middle - 2 * Half, Front, Middle + 2 * Half + 1);
    Dec(Back, ZoneWidth);
  end;
  // the numbers stand in one column, menu or not
  if Row.Count > 0 then
  begin
    Words := CountText(Row.Count);
    if Row.At then
      Words := '@' + Words;
    Canvas.Font.Size := Max(7, Abs(GetFontData(Font.Handle).Height) * 72 div Font.PixelsPerInch - 1);
    Canvas.Font.Style := [fsBold];
    if Row.Hot then
      Back := DrawCount(Canvas, Words, Back, Middle, Scale96ToFont(5), Colors.Hot, clWhite)
    else
      Back := DrawCount(Canvas, Words, Back, Middle, Scale96ToFont(5), Colors.Count, Colors.CountInk);
    Canvas.Font := Font;
  end;
  Dec(Back, Scale96ToFont(4));

  // the left end: a fold's arrow, or what the row is
  Front := ARect.Left + Scale96ToFont(10);
  case Row.Kind of
    skGroup, skNet, skSub:
    begin
      if Row.Kind = skSub then
        Inc(Front, Scale96ToFont(8));
      Chevron(Front + Scale96ToFont(4), not Row.Folded, Colors.Dim);
      Inc(Front, Scale96ToFont(14));
    end;
    skAction:
    begin
      Canvas.Pen.Color := Colors.Dim;
      Canvas.Line(Front + 2, Middle, Front + 4 * Half + 3, Middle);
      Canvas.Line(Front + 2 * Half + 2, Middle - 2 * Half, Front + 2 * Half + 2, Middle + 2 * Half + 1);
      Inc(Front, Scale96ToFont(18));
    end;
    else
      Inc(Front, Scale96ToFont(4));
      if Row.Kind = skNotice then
        Dot(Front + Scale96ToFont(5), msAway)
      else if (Row.Image >= 0) and (Images <> nil) then
        Images.Draw(Canvas, Front, Middle - Images.Height div 2, Row.Image)
      else if Row.Locked then
        Lock(Front + Scale96ToFont(9), Colors.Dim)
      else if Row.Text <> '' then
      begin
        Canvas.Font.Color := Colors.Dim;
        Canvas.TextOut(Front + Scale96ToFont(9) - Canvas.TextWidth('#') div 2, Middle - Canvas.TextHeight('#') div 2, '#');
      end;
      Inc(Front, Scale96ToFont(26));
  end;

  Canvas.Font.Color := Ink;
  if Row.Kind in [skGroup, skNet] then
    Canvas.Font.Style := [fsBold];
  if Row.Kind = skNet then
    Canvas.Font.Size := Abs(GetFontData(Font.Handle).Height) * 72 div Font.PixelsPerInch + 2;
  if Row.Strong then
    Canvas.Font.Style := [fsBold];
  if Row.Slanted then
    Canvas.Font.Style := Canvas.Font.Style + [fsItalic];
  Words := Row.Text;
  Size := Back - Front;
  if Row.Status <> msUnknown then
    Dec(Size, Scale96ToFont(14));
  if Canvas.TextWidth(Words) > Size then
  begin
    Words := UTF8Copy(Words, 1, Canvas.TextFitInfo(Words, Max(0, Size - Canvas.TextWidth('...')))) + '...';
  end;
  Canvas.TextOut(Front, Middle - Canvas.TextHeight('Hg') div 2, Words);
  Dot(Front + Canvas.TextWidth(Words) + Scale96ToFont(6), Row.Status);
end;

procedure TDeskRoomList.SetHover(Index: integer);
begin
  if Index = FHover then
    Exit;
  FHover := Index;
  Invalidate;
end;

procedure TDeskRoomList.SetCurrent(const Key: string);
begin
  if Key = FCurrent then
    Exit;
  FCurrent := Key;
  Invalidate;
end;

procedure TDeskRoomList.MouseMove(Shift: TShiftState; X, Y: integer);
var
  Index: integer;
begin
  inherited MouseMove(Shift, X, Y);
  Index := ItemAtPos(Point(X, Y), True);
  SetHover(Index);
  if RowAt(Index) <> nil then
    Hint := FRows[Index].Hint
  else
    Hint := '';
end;

procedure TDeskRoomList.MouseLeave;
begin
  inherited MouseLeave;
  SetHover(-1);
end;

procedure TDeskRoomList.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
begin
  FPress := PressAt(ItemAtPos(Point(X, Y), True), X);
  if Button = mbRight then
    FPress := prMenu;
  if FPress = prRow then
    inherited MouseDown(Button, Shift, X, Y);
end;

procedure TDeskRoomList.Click;
begin
  if FPress = prRow then
    inherited Click;
end;

procedure TDeskRoomList.KeyDown(var Key: word; Shift: TShiftState);
var
  Row: TSideRow;
begin
  FPress := prRow;
  Row := RowAt(ItemIndex);
  if (Row <> nil) and (Row.Fold <> '') and (Shift = []) then
    if ((Key = VK_LEFT) and not Row.Folded) or ((Key = VK_RIGHT) and Row.Folded) or ((Row.Key = '') and (Key in [VK_RETURN, VK_SPACE])) then
    begin
      Key := 0;
      if Assigned(FOnRowFold) then
        FOnRowFold(Self, ItemIndex);
      Exit;
    end;
  inherited KeyDown(Key, Shift);
end;

procedure TDeskRoomList.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  Index: integer;
begin
  if FPress = prRow then
  begin
    inherited MouseUp(Button, Shift, X, Y);
    Exit;
  end;
  Index := ItemAtPos(Point(X, Y), True);
  if (Button <> mbLeft) or (RowAt(Index) = nil) or (PressAt(Index, X) <> FPress) then
    Exit;
  case FPress of
    prMenu:
      if Assigned(FOnRowMenu) then
        FOnRowMenu(Self, Index, ClientToScreen(Point(MenuRight(Index) - ZoneWidth, ItemRect(Index).Bottom)));
    prFold:
      if Assigned(FOnRowFold) then
        FOnRowFold(Self, Index);
    prAdd:
      if Assigned(FOnRowAdd) then
        FOnRowAdd(Self, Index);
  end;
end;

procedure TDeskRoomList.DoContextPopup(MousePos: TPoint; var Handled: boolean);
var
  Index: integer;
begin
  Handled := True;
  if (MousePos.X < 0) and (MousePos.Y < 0) then
  begin
    Index := ItemIndex;
    if Index >= 0 then
      MousePos := Point(MenuRight(Index) - ZoneWidth, ItemRect(Index).Bottom);
  end
  else
    Index := ItemAtPos(MousePos, True);
  if (RowAt(Index) <> nil) and FRows[Index].HasMenu and Assigned(FOnRowMenu) then
    FOnRowMenu(Self, Index, ClientToScreen(MousePos));
end;

end.
