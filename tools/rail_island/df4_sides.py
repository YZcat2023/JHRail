"""Side skins in donor coordinates; one shared longitudinal layout for both sides."""
import numpy as np


def build(f, lod):
    X, Y, Z = np.eye(3)
    lin = np.linspace
    grid, tube, box = f['grid'], f['tube'], f['box']
    # Allow space for the central access door, and preserve the longitudinal
    # offset of the radiator relative to the engine room on the opposite side.
    upper = [(-7.04,-6.10),(-5.22,-4.31),(-3.14,-2.22),(-1.57,-.67),(-.224,.143),(.43,1.34),(2.0,2.92)]
    cooling = [(3.635+i*1.15,4.655+i*1.15) for i in range(4)]
    for sign in (-1,1):
        out = sign*Z

        def point(x,y,z=1.6):
            a,b,c = np.broadcast_arrays(x,y,z)
            return a[...,None]*X+b[...,None]*Y+c[...,None]*out

        def panel(mat,x0,x1,y0,y1,z=1.6):
            grid(mat,[point([x0,x1],y,z) for y in (y0,y1)],out,out)

        def screw(x,y,z):
            if lod==2 and y>2.8:
                return
            a=lin(0,np.pi*2,[7,5,4][lod])
            c=point(x,y,z)
            disk=.007*(np.cos(a)[:,None]*X+np.sin(a)[:,None]*Y)
            grid('fastener',[c+disk,c+out*.004+disk*.18],out,out)

        def rim(x0,x1,y0,y1,r,profile,mat):
            center=point((x0+x1)*.5,(y0+y1)*.5,0)
            rings=[]
            for inset,z in profile:
                uv=f['outline']((x1-x0)*.5-inset,(y1-y0)*.5-inset,max(.004,r-inset))
                rings.append(center+point(uv[:,0],uv[:,1],z))
            grid(mat,rings,out,wrap=True)

        def aperture(x0,x1,y0,y1,bt,tp,fan):
            # The strips extend to the cut edge. The lip rolls inward and
            # finishes in an actual recessed duct or on the glazing bed.
            r=.052 if fan else .068
            theta=lin(0,np.pi*.5,[6,4,3][lod])
            u=np.r_[x0+r*(1-np.cos(theta)),x1-r+r*np.sin(theta)]
            delta=r-np.sqrt(np.maximum(0,r*r-np.maximum(0,np.maximum(x0+r-u,u-x1+r))**2))
            grid('paint',[point(u,bt),point(u,y0+delta)],out,out)
            grid('paint',[point(u,y1-delta),point(u,tp)],out,out)
            rim(x0,x1,y0,y1,r,[(-.019,1.599),(-.013,1.61),(.002,1.615),(.011,1.607),(.014,1.593)],'lip')
            if fan:
                rim(x0,x1,y0,y1,r,[(.013,1.598),(.014,1.583),(.014,1.472),(.019,1.462)],'duct')
                panel('radiator',x0,x1,y0,y1,1.456)
                # Thin flat perforated screen is an alpha-cut mesh, separate
                # from the overlapping inclined metal blades in front of it.
                panel('screen',x0+.01,x1-.01,y0+.01,y1-.01,1.488)
                for x in (x0+.24,x1-.24):
                    box('duct',point(x,(y0+y1)*.5,1.481),np.array([.024,y1-y0,.028]))
                # Keep pitch and angle at every LOD. Reduce the turned edges
                # and folded trailing lip, never replace the blades by a decal.
                count = 25 if y0<2.8 else 23
                pitch = (x1-x0-.038)/count
                cross = [[(-.32,-.051),(-.29,-.046),(.23,-.010),(.32,-.008),(.37,-.012)],
                         [(-.32,-.051),(.26,-.009),(.37,-.012)],
                         [(-.32,-.051),(.34,-.009)]][lod]
                cross=np.array(cross)
                for i in range(count):
                    x=x0+.019+(i+.5)*pitch
                    end=max(0,.041-min(x-x0,x1-x))
                    b,t=y0+.014+end,y1-.014-end
                    path=point(x+pitch*cross[:,0],0,1.604+cross[:,1])
                    # Front faces the observer on the -X side of the blade.
                    # The dark return is behind that plane, never overlaid on it.
                    grid('blade',[path+b*Y,path+t*Y],out-X)
                    back=path+.002*X-.001*out
                    grid('bladeBack',[back+b*Y,back+t*Y],X-out)
                    if lod==0:
                        grid('lip',[path[-1]+np.array([b,t])[:,None]*Y,
                                    back[-1]+np.array([b,t])[:,None]*Y],out+X)
                for x in (x0-.008,x1+.008):
                    for y in (y0+.083,y1-.083):
                        screw(x,y,1.614)
            else:
                rim(x0,x1,y0,y1,r,[(.01,1.595),(.016,1.601),(.029,1.594),(.033,1.551)],'gasket')
                for depth,n in [(1.576,out),(1.568,-out)]:
                    grid('window',[point(u,y0+delta,depth),point(u,y1-delta,depth)],n,n)
                panel('machinery',x0-.035,x1+.035,y0-.035,y1+.035,1.22)
                for x in (x0-.015,x1+.015):
                    grid('duct',[point(x,y,[1.21,1.56]) for y in (y0-.02,y1+.02)],X if x<x1 else -X)
                for y in (y0-.01,y1+.01):
                    grid('duct',[point([x0,x1],y,z) for z in (1.21,1.56)],Y if y<y1 else -Y)
                if lod<2 and x1-x0>.5:
                    for x in (x0+.18,x1-.12):
                        tube('duct',point(x,[y0-.02,y1+.02],1.33),.022,X)

        def hatch(l,h):
            # Flush engine-room lid, rolled rebate, hinge leaves and catches.
            bt,tp=2.046,2.555
            rim(l,h,bt,tp,.035,[(-.009,1.599),(-.007,1.609),(.003,1.614),(.009,1.603)],'joint')
            rim(l,h,bt,tp,.035,[(.007,1.601),(.016,1.619),(.024,1.622),(.033,1.614)],'lip')
            panel('paint',l+.026,h-.026,bt+.026,tp-.026,1.612)
            for x in (l+.117,h-.117):
                tube('lip',point([x-.053,x+.053],tp,1.618),.014,Y)
                box('lip',point(x,tp-.022,1.62),np.array([.074,.045,.009]))
                box('joint',point(x,bt+.027,1.625),np.array([.047,.058,.011]))
                screw(x,bt+.027,1.631)
            if lod<2:
                x=(l+h)/2
                a=lin(0,np.pi/2,5)
                u=np.r_[x-.081+.019*(1-np.cos(a)),x+.062+.019*np.sin(a)]
                z=np.r_[1.621+.019*np.sin(a),1.621+.019*np.cos(a)]
                tube('lip',point(u,bt+.073,z),.008,Y)

        # Do not lay the red skin behind the original yellow waist and sill
        # bands. They occupy the same plane and would fight at oblique angles.
        panel('paint',-8.2503,8.25,1.2,1.53)
        for bt,tp,openings in [(1.625,2.71,cooling),(2.88,3.69,upper+cooling)]:
            left=-8.2503
            for l,h in openings:
                panel('paint',left,l,bt,tp)
                fan=l>3.5
                low,high=(1.808,2.658) if bt<2 else ((2.947,3.475) if fan else (2.943,3.465))
                if l<0<h: low,high=3.0,3.47
                aperture(l,h,low,high,bt,tp,fan)
                left=h
            panel('paint',left,8.25,bt,tp)
        for l,h in upper:
            if not l<0<h:
                hatch(l+.019,h-.019)
        for x in [3.527,4.72,5.87,7.02,8.18]:
            panel('joint',x-.006,x+.006,1.752,2.687,1.604)
            if lod<2:
                tube('lip',point(x+.013,[1.755,2.685],1.606),.008,X)
        # The entry doors retain their original windows, seams and steps.
        for x in (-8.73,-.05,8.73):
            for s in (-1,1):
                u=x+s*(.361 if x!=-.05 else .32)
                a=lin(0,np.pi/2,[7,4,3][lod])
                ys = np.r_[1.446+.044*(1-np.cos(a)),2.914+.044*np.sin(a)]
                zs = np.r_[1.613+.044*np.sin(a),1.613+.044*np.cos(a)]
                tube('rail',point(u,np.r_[1.446,ys,2.958],np.r_[1.593,zs,1.593]),.014,X)
                for y in (1.446,2.958):
                    tube('lip',point(u,y,[1.596,1.617]),.027,X)
            if lod<2:
                for y in (1.956,2.47,3.393):
                    box('lip',point(x+.274,y,1.617),np.array([.048,.094,.022]))
                    tube('joint',point(x+.284,[y-.054,y+.054],1.631),.011,X)
                tube('rail',point(x-.218,2.539,[1.596,1.64]),.022,Y)
                tube('rail',point([x-.218,x-.125],2.539,1.639),.012,Y)
        # Closing battens and the horizontal sill below the radiator bank.
        box('lip',point(5.89,1.778,1.609),np.array([4.602,.021,.024]))
