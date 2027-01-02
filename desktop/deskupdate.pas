unit DeskUpdate;

{ Updates and installing, in the builds that are handed out: they are made
  with the package Houston and -dHOUSTON.  A build without them leaves this
  unit out. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Menus, HoustonComponents;

type
  TUpdates = class(TDataModule)
    Link: THoustonLink;
    Updater: THoustonUpdater;
    Installer: THoustonInstaller;
  private
    procedure InstallClick(Sender: TObject);
    procedure UpdateClick(Sender: TObject);
  public
    { The two entries of the Help menu, before the entry at Index. }
    procedure AddTo(Menu: TMenuItem; Index: integer);
  end;

var
  Updates: TUpdates;

implementation

uses
  HoustonProtocol;

{$R *.lfm}

procedure TUpdates.AddTo(Menu: TMenuItem; Index: integer);

  procedure Put(const Words: string; Work: TNotifyEvent);
  var
    Item: TMenuItem;
  begin
    Item := TMenuItem.Create(Menu);
    Item.Caption := Words;
    Item.OnClick := Work;
    Menu.Insert(Index, Item);
    Inc(Index);
  end;

begin
  Put('Check for updates...', @UpdateClick);
  if not Installer.IsInstalledCopy then
    Put('Install for this account...', @InstallClick);
end;

procedure TUpdates.UpdateClick(Sender: TObject);
begin
  Updater.Execute;
end;

procedure TUpdates.InstallClick(Sender: TObject);
begin
  Installer.Execute;
end;

initialization
  // the Qt6 build asks for Qt6 updates; the GTK3 one is the plain Linux build
  {$IFDEF LCLQt6}
  HoustonVariant := 'qt6';
  {$ENDIF}
end.
