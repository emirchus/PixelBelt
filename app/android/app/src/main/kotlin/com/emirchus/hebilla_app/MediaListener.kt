package com.emirchus.hebilla_app

import android.service.notification.NotificationListenerService

/**
 * Servicio vacío: Android solo deja leer las sesiones de medios de otras apps
 * (qué está sonando) si el usuario le da "Acceso a notificaciones" a una app
 * que declare un NotificationListenerService.
 */
class MediaListener : NotificationListenerService()
