<?xml version="1.0" encoding="UTF-8"?>
<!--
* SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
* SPDX-License-Identifier: MIT
-->
<xsl:stylesheet xmlns:xsl="http://www.w3.org/1999/XSL/Transform" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:z="https://www.zerocracy.com" version="2.0" exclude-result-prefixes="xs z">
  <xsl:function name="z:iso-week" as="xs:string">
    <xsl:param name="dt" as="xs:dateTime"/>
    <xsl:variable name="d" select="xs:date($dt)"/>
    <xsl:variable name="ref" select="adjust-date-to-timezone(xs:date('2024-01-01'), timezone-from-date($d))"/>
    <xsl:variable name="days" select="xs:integer(($d - $ref) div xs:dayTimeDuration('P1D'))"/>
    <xsl:variable name="dow" select="($days mod 7 + 7) mod 7 + 1"/>
    <xsl:variable name="off" select="4 - $dow"/>
    <xsl:variable name="thu" select="if ($off ge 0) then $d + xs:dayTimeDuration(concat('P', $off, 'D')) else $d - xs:dayTimeDuration(concat('P', -$off, 'D'))"/>
    <xsl:value-of select="concat(format-number(year-from-date($thu), '0000'), '-W', format-date($thu, '[W01]'))"/>
  </xsl:function>
  <xsl:function name="z:snake-case-to-title" as="xs:string">
    <xsl:param name="line" as="xs:string"/>
    <xsl:variable name="words" select="tokenize($line, '_')"/>
    <xsl:value-of select="string-join(for $word in $words return concat(upper-case(substring($word, 1, 1)), substring($word, 2)), ' ')"/>
  </xsl:function>
  <xsl:function name="z:source-mean" as="xs:decimal?">
    <xsl:param name="point" as="element()"/>
    <xsl:variable name="source" select="$point/../*[name() = substring-after(name($point), 'n_')][1]"/>
    <xsl:variable name="all" select="($source/v, $source[not(v)])"/>
    <xsl:variable name="values" select="if (starts-with(name($point), 'n_some_')) then $all else $all[1]"/>
    <xsl:variable name="numbers" as="xs:decimal*">
      <xsl:for-each select="$values[not(@t) or @t = ('I', 'F')]">
        <xsl:sequence select="if (not(@t = 'F') and . castable as xs:decimal) then xs:decimal(.) else for $v in z:num(.) return xs:decimal($v)"/>
      </xsl:for-each>
    </xsl:variable>
    <xsl:sequence select="if (count($values) = count($numbers)) then avg($numbers) else ()"/>
  </xsl:function>
  <xsl:function name="z:share-baseline" as="xs:boolean">
    <!-- Older exports normalized these representations independently. Verify the stored ratios before joining them. -->
    <xsl:param name="points" as="element()+"/>
    <xsl:param name="earlier" as="element(f)*"/>
    <xsl:variable name="samples" as="element(s)*">
      <xsl:for-each select="$points">
        <xsl:variable name="mean" select="z:source-mean(.)"/>
        <xsl:variable name="ratio" select="z:num(.)"/>
        <xsl:if test="exists($mean) and exists($ratio)">
          <s mean="{$mean}" ratio="{$ratio}"/>
        </xsl:if>
      </xsl:for-each>
    </xsl:variable>
    <xsl:variable name="names" select="distinct-values($points/name())"/>
    <xsl:variable name="anchor" select="$samples[@ratio != -1 and xs:decimal(@mean) != 0][1]"/>
    <xsl:variable name="visible" select="for $s in $samples[@ratio = 0] return xs:decimal($s/@mean)[. != 0]"/>
    <xsl:variable name="prior" select="for $p in $earlier/*[name() = $names and z:num(.) = 0] return z:source-mean($p)[. != 0]"/>
    <xsl:variable name="inferred" select="if ($anchor) then xs:decimal($anchor/@mean) div (1 + xs:decimal(xs:double($anchor/@ratio))) else ()"/>
    <xsl:variable name="baseline" select="($visible, $prior, $inferred)[1]"/>
    <xsl:sequence select="if (count($samples) != count($points) or empty($baseline[. != 0])) then false() else every $s in $samples satisfies z:matches-ratio(xs:decimal($s/@mean) - $baseline, $baseline, xs:double($s/@ratio))"/>
  </xsl:function>
  <xsl:function name="z:matches-ratio" as="xs:boolean">
    <xsl:param name="change" as="xs:decimal"/>
    <xsl:param name="baseline" as="xs:decimal"/>
    <xsl:param name="ratio" as="xs:double"/>
    <!-- Decimal division can round a very small change. Check the floating-point quotient as well. -->
    <xsl:sequence select="if ($ratio = 0) then $change = 0 else $ratio = (xs:double($change div $baseline), xs:double($change) div xs:double($baseline))"/>
  </xsl:function>
  <xsl:template name="qo-section">
    <xsl:param name="what" as="xs:string"/>
    <xsl:param name="title" as="xs:string"/>
    <xsl:param name="colors" as="xs:string" select="'n_composite:orange'"/>
    <xsl:param name="before"/>
    <xsl:variable name="relative" select="$what = ('quality-of-service', 'quantity-of-deliverables')"/>
    <xsl:variable name="history" select="/fb/f[what=$what and z:when(when) &lt;= xs:dateTime($today)]"/>
    <xsl:variable name="observations" select="$history[z:when(when) &gt; (xs:dateTime($today) - xs:dayTimeDuration('P180D'))]"/>
    <xsl:variable name="paired" as="xs:string*">
      <xsl:for-each-group select="$observations[$what = ('quality-of-service', 'quantity-of-deliverables')]/*[matches(name(), '^n_(average|some)_')]" group-by="replace(name(), '^n_(average|some)_', '')">
        <xsl:variable name="points" select="current-group()"/>
        <xsl:if test="count(distinct-values($points/name())) = 2 and z:share-baseline($points, $history except $observations)">
          <xsl:sequence select="concat('n_some_', current-grouping-key())"/>
        </xsl:if>
      </xsl:for-each-group>
    </xsl:variable>
    <xsl:variable name="raw" as="element(f)*">
      <xsl:for-each select="$observations">
        <xsl:variable name="samples" select="*[name() = $paired]"/>
        <xsl:choose>
          <xsl:when test="empty($samples)">
            <xsl:sequence select="."/>
          </xsl:when>
          <xsl:otherwise>
            <f>
              <xsl:copy-of select="when | (*[starts-with(name(), 'n_')] except $samples)"/>
              <xsl:for-each select="$samples">
                <xsl:element name="{replace(name(), '^n_some_', 'n_average_')}">
                  <xsl:copy-of select="@* | node()"/>
                </xsl:element>
              </xsl:for-each>
            </f>
          </xsl:otherwise>
        </xsl:choose>
      </xsl:for-each>
    </xsl:variable>
    <xsl:variable name="facts">
      <xsl:for-each-group select="$raw" group-by="z:iso-week(z:when(when))">
        <xsl:variable name="week" as="element(f)*">
          <xsl:perform-sort select="current-group()">
            <xsl:sort select="if ($relative and _id castable as xs:integer) then xs:integer(_id) else ()"/>
          </xsl:perform-sort>
        </xsl:variable>
        <xsl:variable name="latest" select="max(for $x in $week return z:when($x/when))"/>
        <f>
          <xsl:copy-of select="$week[z:when(when) = $latest][last()]/when"/>
          <xsl:for-each select="distinct-values($week/*[starts-with(name(), 'n_')]/name())">
            <xsl:variable name="n" select="."/>
            <xsl:variable name="has" select="$week[*[name()=$n]]"/>
            <xsl:variable name="finite" select="$has[exists(z:num(*[name()=$n]))]"/>
            <xsl:variable name="points" select="if (exists($finite)) then $finite else $has"/>
            <xsl:variable name="last" select="max(for $x in $points return z:when($x/when))"/>
            <xsl:copy-of select="$points[z:when(when) = $last][last()]/*[name()=$n]"/>
          </xsl:for-each>
        </f>
      </xsl:for-each-group>
    </xsl:variable>
    <h2>
      <xsl:value-of select="$title"/>
    </h2>
    <xsl:choose>
      <xsl:when test="empty($facts/f)">
        <p class="darkred">
          <xsl:text>No information visible at the moment.</xsl:text>
        </p>
      </xsl:when>
      <xsl:otherwise>
        <xsl:if test="$relative">
          <p>Values show the change relative to each metric's first measurement. A value of 0 means no change, 0.5 means +50%, and -0.5 means -50%.</p>
        </xsl:if>
        <xsl:if test="$before != ''">
          <xsl:copy-of select="$before"/>
        </xsl:if>
        <div class="qo-section">
          <canvas id="{$what}">
            <xsl:text> </xsl:text>
          </canvas>
        </div>
        <details id="{$what}-lines" hidden="hidden">
          <summary>
            <xsl:text>Choose chart lines</xsl:text>
          </summary>
          <label>
            <xsl:text>Chart line </xsl:text>
            <select>
              <xsl:text> </xsl:text>
            </select>
          </label>
          <label>
            <input type="checkbox"/>
            <xsl:text> Visible</xsl:text>
          </label>
          <table>
            <caption>
              <xsl:text>Chart values</xsl:text>
            </caption>
            <thead>
              <tr>
                <th scope="col">Week</th>
                <th scope="col">
                  <xsl:value-of select="if ($relative) then 'Relative change' else 'Value'"/>
                </th>
              </tr>
            </thead>
            <tbody>
              <xsl:text> </xsl:text>
            </tbody>
          </table>
        </details>
        <xsl:variable name="ordered" as="element(f)*">
          <xsl:perform-sort select="$facts/f">
            <xsl:sort select="z:when(when)"/>
          </xsl:perform-sort>
        </xsl:variable>
        <xsl:variable name="js-content">
          <xsl:text>$(function(){qo_render('</xsl:text>
          <xsl:value-of select="$what"/>
          <xsl:text>',{labels:[</xsl:text>
          <xsl:for-each select="$ordered">
            <xsl:if test="position() &gt; 1">
              <xsl:text>,</xsl:text>
            </xsl:if>
            <xsl:text>'</xsl:text>
            <xsl:value-of select="format-date(xs:date(z:when(when)), '[M1]/[D1]')"/>
            <xsl:text>'</xsl:text>
          </xsl:for-each>
          <xsl:text>],fullDates:[</xsl:text>
          <xsl:for-each select="$ordered">
            <xsl:if test="position() &gt; 1">
              <xsl:text>,</xsl:text>
            </xsl:if>
            <xsl:text>'</xsl:text>
            <xsl:value-of select="format-date(xs:date(z:when(when)), '[D1] [MN,*-3] [Y]')"/>
            <xsl:text>'</xsl:text>
          </xsl:for-each>
          <xsl:text>],</xsl:text>
          <xsl:text>datasets:[</xsl:text>
          <xsl:for-each select="distinct-values($facts/f/*[starts-with(name(), 'n_')]/name())">
            <xsl:sort select="."/>
            <xsl:variable name="n" select="."/>
            <xsl:if test="position() &gt; 1">
              <xsl:text>,</xsl:text>
            </xsl:if>
            <xsl:text>{label:'</xsl:text>
            <xsl:value-of select="if ($n = ('n_cpi', 'n_spi')) then upper-case(substring-after($n, 'n_')) else z:snake-case-to-title(substring-after($n, 'n_'))"/>
            <xsl:text>',borderColor:</xsl:text>
            <xsl:variable name="c" select="substring-before(substring-after(concat(',', $colors, ','), concat(',', $n, ':')), ',')"/>
            <xsl:choose>
              <xsl:when test="$c">
                <xsl:text>'</xsl:text>
                <xsl:value-of select="$c"/>
                <xsl:text>'</xsl:text>
              </xsl:when>
              <xsl:otherwise>
                <xsl:text>chroma.hsl(</xsl:text>
                <xsl:value-of select="round(position() * 137.508) mod 360"/>
                <xsl:text>,0.6,0.45).hex()</xsl:text>
                <xsl:text>,borderWidth:1</xsl:text>
              </xsl:otherwise>
            </xsl:choose>
            <xsl:if test="contains(substring-after($n, 'n_'), '_')">
              <xsl:text>,hidden:true</xsl:text>
            </xsl:if>
            <xsl:text>,data:[</xsl:text>
            <xsl:for-each select="$ordered">
              <xsl:if test="position() &gt; 1">
                <xsl:text>,</xsl:text>
              </xsl:if>
              <xsl:variable name="cell" select="normalize-space(z:value(*[name()=$n][1]))"/>
              <xsl:choose>
                <xsl:when test="not($cell castable as xs:double)">
                  <xsl:text>null</xsl:text>
                </xsl:when>
                <xsl:otherwise>
                  <xsl:variable name="num" select="xs:double($cell)"/>
                  <xsl:choose>
                    <xsl:when test="$num != $num or abs($num) = xs:double('INF')">
                      <xsl:text>null</xsl:text>
                    </xsl:when>
                    <xsl:otherwise>
                      <xsl:value-of select="$num"/>
                    </xsl:otherwise>
                  </xsl:choose>
                </xsl:otherwise>
              </xsl:choose>
            </xsl:for-each>
            <xsl:text>]}</xsl:text>
          </xsl:for-each>
          <xsl:text>]});});</xsl:text>
        </xsl:variable>
        <xsl:call-template name="script-with-cdata">
          <xsl:with-param name="content" select="string($js-content)"/>
        </xsl:call-template>
      </xsl:otherwise>
    </xsl:choose>
  </xsl:template>
</xsl:stylesheet>
