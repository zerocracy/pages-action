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
  <xsl:function name="z:metric-label" as="xs:string">
    <xsl:param name="n" as="xs:string"/>
    <xsl:sequence select="if ($n = ('n_cpi', 'n_spi')) then upper-case(substring-after($n, 'n_')) else z:snake-case-to-title(substring-after($n, 'n_'))"/>
  </xsl:function>
  <xsl:template name="qo-section">
    <xsl:param name="what" as="xs:string"/>
    <xsl:param name="title" as="xs:string"/>
    <xsl:param name="colors" as="xs:string" select="'n_composite:orange'"/>
    <xsl:param name="before"/>
    <xsl:variable name="relative" select="$what = ('quality-of-service', 'quantity-of-deliverables')"/>
    <xsl:variable name="raw" select="/fb/f[what=$what and z:when(when) &gt; (xs:dateTime($today) - xs:dayTimeDuration('P180D')) and z:when(when) &lt;= xs:dateTime($today)]"/>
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
        <xsl:if test="$facts/f/*[starts-with(name(), 'n_')][exists(z:num(.))]">
          <details id="{$what}-data">
            <summary>
              <xsl:text>View chart data</xsl:text>
            </summary>
            <table>
              <caption>
                <xsl:value-of select="$title"/>
              </caption>
              <thead>
                <tr>
                  <xsl:for-each select="'Week', 'Metric', 'Value'">
                    <th scope="col">
                      <xsl:value-of select="."/>
                    </th>
                  </xsl:for-each>
                </tr>
              </thead>
              <tbody>
                <xsl:for-each select="$facts/f">
                  <xsl:sort select="z:when(when)"/>
                  <xsl:variable name="week" select="z:iso-week(z:when(when))"/>
                  <xsl:for-each select="*[starts-with(name(), 'n_')][exists(z:num(.))]">
                    <xsl:sort select="name()"/>
                    <tr>
                      <td>
                        <xsl:value-of select="$week"/>
                      </td>
                      <td>
                        <xsl:value-of select="z:metric-label(name())"/>
                      </td>
                      <td>
                        <xsl:value-of select="z:num(.)"/>
                      </td>
                    </tr>
                  </xsl:for-each>
                </xsl:for-each>
              </tbody>
            </table>
          </details>
        </xsl:if>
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
            <xsl:value-of select="z:metric-label($n)"/>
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
