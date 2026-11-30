package nl.lrvdlinden.aalerts.ui

import android.annotation.SuppressLint
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.outlined.Layers
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import nl.lrvdlinden.aalerts.tr

private val RED = Color(0xFFDC2626)

/**
 * Regional news (112 Nieuws, Omroep Gelderland) opens the source's own article inside the app, like iOS:
 * back arrow, source name with the domain, share button and a red loading bar.
 */
@SuppressLint("SetJavaScriptEnabled")
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NieuwsWebScreen(bronnen: List<Pair<String, String>>, nav: Nav) {
    val ctx = LocalContext.current
    var keuze by remember { mutableIntStateOf(0) }
    var menu by remember { mutableStateOf(false) }
    val (bron, url) = bronnen[keuze.coerceIn(0, bronnen.lastIndex)]
    var voortgang by remember { mutableIntStateOf(0) }
    var kanTerug by remember { mutableStateOf(false) }
    var web by remember { mutableStateOf<WebView?>(null) }
    val basis = { h: String? -> h.orEmpty().split('.').takeLast(2).joinToString(".") }
    val eigenHost = Uri.parse(url).host
    val hostNu by rememberUpdatedState(eigenHost)

    // Back first goes back inside the source's site, then out of the web view.
    BackHandler(enabled = kanTerug) { web?.goBack() }

    Scaffold(containerColor = MaterialTheme.colorScheme.background, topBar = {
        Column {
            TopAppBar(
                title = {
                    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(bron, fontWeight = FontWeight.SemiBold, fontSize = 17.sp, maxLines = 1)
                        Text(eigenHost?.removePrefix("www.") ?: "", color = Muted, fontSize = 11.sp, maxLines = 1)
                    }
                },
                navigationIcon = { IconButton(onClick = { nav.back() }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, tr("Terug", "Back")) } },
                actions = {
                    // The same incident at other sources: switch between their articles.
                    if (bronnen.size > 1) Box {
                        IconButton(onClick = { menu = true }) { Icon(Icons.Outlined.Layers, tr("Andere bron", "Other source")) }
                        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                            bronnen.forEachIndexed { i, (naam, _) ->
                                DropdownMenuItem(text = { Text(naam, fontWeight = if (i == keuze) FontWeight.Bold else FontWeight.Normal) },
                                    onClick = { keuze = i; menu = false; voortgang = 0; web?.loadUrl(bronnen[i].second) })
                            }
                        }
                    }
                    IconButton(onClick = {
                        val link = web?.url ?: url
                        ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, link), tr("Delen", "Share")))
                    }) { Icon(Icons.Outlined.Share, tr("Delen", "Share")) }
                },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
            )
            Box(Modifier.fillMaxWidth().height(3.dp)) {
                if (voortgang < 100) LinearProgressIndicator(progress = { voortgang / 100f }, color = RED, trackColor = Color.Transparent, modifier = Modifier.fillMaxSize())
            }
        }
    }) { pad ->
        AndroidView(
            modifier = Modifier.padding(pad).fillMaxSize(),
            factory = { c ->
                WebView(c).apply {
                    settings.javaScriptEnabled = true
                    settings.domStorageEnabled = true
                    webChromeClient = object : WebChromeClient() {
                        override fun onProgressChanged(view: WebView, newProgress: Int) { voortgang = newProgress }
                    }
                    webViewClient = object : WebViewClient() {
                        override fun onPageStarted(view: WebView, u: String?, favicon: Bitmap?) { kanTerug = view.canGoBack() }
                        override fun onPageFinished(view: WebView, u: String?) { kanTerug = view.canGoBack() }
                        // Links to other sites (ads, social) open in the browser; the source's own pages stay here.
                        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                            val doel = request.url
                            if (!request.hasGesture() || basis(doel.host) == basis(hostNu)) return false
                            runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, doel)) }
                            return true
                        }
                    }
                    loadUrl(url)
                    web = this
                }
            },
        )
    }
}
