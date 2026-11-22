#ifndef TASUI_BACKEND_H
#define TASUI_BACKEND_H

#include <QHash>
#include <QJsonObject>
#include <QObject>
#include <QProcess>
#include <QString>
#include <QVariantMap>

#include <functional>

#include "inputmodel.h"
class QLocalSocket;
class QTimer;

/* Owns the headless libTAS process, the control socket and the input data
 * mirror. Requests are newline-delimited JSON over a Unix stream socket. */
class Backend : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap state READ state NOTIFY stateChanged)
    Q_PROPERTY(bool sessionRunning READ sessionRunning NOTIFY sessionRunningChanged)
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)
    Q_PROPERTY(InputModel *inputModel READ inputModel CONSTANT)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(QString initialGame READ initialGame CONSTANT)
    Q_PROPERTY(QString initialMovie READ initialMovie CONSTANT)
    Q_PROPERTY(QVariantList markers READ markers NOTIFY markersChanged)
    Q_PROPERTY(QVariantList availableInputs READ availableInputs NOTIFY availableInputsChanged)
    Q_PROPERTY(QString previewSource READ previewSource NOTIFY previewChanged)
    Q_PROPERTY(QString alertText READ alertText NOTIFY alertChanged)

public:
    explicit Backend(QObject *parent = nullptr);
    ~Backend() override;

    QVariantMap state() const { return m_state; }
    bool sessionRunning() const { return m_process.state() != QProcess::NotRunning; }
    bool connected() const;
    InputModel *inputModel() const { return m_inputModel; }
    QString error() const { return m_error; }
    QString initialGame() const { return m_initialGame; }
    QString initialMovie() const { return m_initialMovie; }
    QVariantList markers() const { return m_markers; }
    QVariantList availableInputs() const { return m_availableInputs; }
    QString previewSource() const { return m_previewSource; }
    QString alertText() const { return m_alertText; }

    void setInitialGame(const QString &path) { m_initialGame = path; }
    void setInitialMovie(const QString &path) { m_initialMovie = path; }

    Q_INVOKABLE void startSession(const QVariantMap &options);
    Q_INVOKABLE void attachToBackend(const QString &path);
    Q_INVOKABLE void stopSession();
    Q_INVOKABLE void pause(bool paused);
    Q_INVOKABLE void frameAdvance();
    Q_INVOKABLE void setFastForward(bool on);
    Q_INVOKABLE void saveState(int slot);
    Q_INVOKABLE void loadState(int slot);
    Q_INVOKABLE void saveMovie();
    Q_INVOKABLE void refreshInputs();
    Q_INVOKABLE void setInput(int frame, int column, int value);
    Q_INVOKABLE void insertFrames(int frame, int count);
    Q_INVOKABLE void removeFrames(int frame, int count);
    Q_INVOKABLE void undoEditor();
    Q_INVOKABLE void redoEditor();
    Q_INVOKABLE void editFrameEvents(int frame);
    Q_INVOKABLE void browseGame();
    Q_INVOKABLE void browseMovie();
    Q_INVOKABLE QString defaultMoviePath(const QString &game) const;
    Q_INVOKABLE void showNative(const QString &name);
    Q_INVOKABLE void setSpeed(int divisor);
    Q_INVOKABLE void takeScreenshot();
    Q_INVOKABLE void addMarker(int frame, const QString &text);
    Q_INVOKABLE void removeMarker(int frame);
    Q_INVOKABLE void refreshMarkers();
    Q_INVOKABLE void toggleEncode();
    Q_INVOKABLE void setAutoRestart(bool on);
    Q_INVOKABLE void setPauseAtFrame(int frame);
    Q_INVOKABLE void setFastForwardMode(int mode);
    Q_INVOKABLE void setFastForwardRender(int render);
    Q_INVOKABLE void exportMovie(const QString &path);
    Q_INVOKABLE void loadBranch(int slot);
    Q_INVOKABLE void setMouseRelative(bool on);
    Q_INVOKABLE void setInputFlag(int column, const QString &flag, bool on);
    Q_INVOKABLE void setRealtime(int sec, int nsec);
    Q_INVOKABLE void seek(int frame);
    Q_INVOKABLE void clearAlert() { m_alertText.clear(); emit alertChanged(); }
    Q_INVOKABLE void requestAvailableInputs();
    Q_INVOKABLE void addColumn(int type, int which, const QString &description);

signals:
    void stateChanged();
    void sessionRunningChanged();
    void connectedChanged();
    void errorChanged();
    void pathBrowsed(const QString &kind, const QString &path);
    void markersChanged();
    void availableInputsChanged();
    void previewChanged();
    void alertChanged();
    void screenshotTaken(const QString &path);

private:
    using Callback = std::function<void(const QJsonObject &)>;

    void ensureSocket();
    void request(const QString &command, const QJsonObject &args = {}, Callback callback = {});
    void handleLine(const QByteArray &line);
    void onSocketConnected();
    void setError(const QString &error);
    void pollState();
    void pollPreview();
    void fetchChunk(int generation, int start, int total);
    void setState(const QJsonObject &state);
    QString socketPath() const;

    InputModel *m_inputModel;
    QProcess m_process;
    QLocalSocket *m_socket = nullptr;
    QTimer *m_pollTimer;
    QTimer *m_connectTimer;
    QHash<int, Callback> m_pending;
    int m_nextId = 1;
    int m_connectAttempts = 0;
    int m_inputGeneration = 0;
    int m_lastFrameCount = -1;
    QVariantMap m_state;
    QString m_error;
    QString m_initialGame;
    QString m_initialMovie;
    QString m_runtimeDir;
    QString m_socketPath;
    QString m_pendingAuthor;
    QString m_pendingDebug;
    bool m_pendingSkipSettings = false;
    int m_pendingFpsNum = 60;
    int m_pendingFpsDen = 1;
    int m_pendingElapsedSec = 0;
    int m_pendingElapsedNsec = 0;
    int m_pendingRealSec = 0;
    int m_pendingRealNsec = 0;
    QVariantList m_markers;
    QVariantList m_availableInputs;
    QString m_previewSource;
    QString m_alertText;
    QTimer *m_previewTimer;
};

#endif
